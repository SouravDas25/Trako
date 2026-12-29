"""Login through the external OAuth 2.1 / OIDC auth server of the Trako backend: authorization code with PKCE.

The profile keeps the access token as "token", where a password login puts Trako's own token. Next to it are:
- "sso": what it takes to renew that token. The refresh token is only ever sent to the auth server that issued it.
- "sso_pending": a login that was started and still has to be finished with the address the browser ended up at.

Error messages and logs must not contain tokens, codes or addresses with a code.
"""
import base64
import hashlib
import json
import os
import secrets
import sys
import threading
import time
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any
from urllib.parse import parse_qsl, urlencode, urlsplit

from tracko_sdk.models.external_auth_server import ExternalAuthServer
from urllib3.exceptions import HTTPError, SSLError

from .config import config_lock, get_profile_config, update_profile
from .tls import certificate_problem, https_pool

# The desktop app uses the same address, so it is already registered on the auth server.
REDIRECT_PORT = 43823
REDIRECT_PATH = "/oauth2redirect"
REDIRECT_URI = f"http://127.0.0.1:{REDIRECT_PORT}{REDIRECT_PATH}"

REQUEST_TIMEOUT_SECONDS = 25
BROWSER_TIMEOUT_SECONDS = 300
# Renew this long before the token expires, so that it lasts for the whole command.
RENEW_BEFORE_SECONDS = 120

LOGIN_AGAIN = "Run 'trako auth login --sso' to log in again."
UNREACHABLE = "Could not reach the sign-in server. Please try again."


class SsoError(Exception):
    """A failed login or renewal. The message can be shown to the user."""


# --- Logging in ---------------------------------------------------------------


def start_login(profile_name: str, base_url: str, server: ExternalAuthServer) -> str:
    """Remember a new login in the profile, and return the link that the user has to open."""
    endpoints = _discover(server.issuer)
    code_verifier = secrets.token_urlsafe(48)
    state = secrets.token_urlsafe(32)
    update_profile(profile_name, {"sso_pending": {
        "base_url": base_url,
        "issuer": server.issuer,
        "client_id": server.client_id,
        "resource": server.resource,
        "token_endpoint": endpoints["token_endpoint"],
        "revocation_endpoint": endpoints.get("revocation_endpoint"),
        "state": state,
        "code_verifier": code_verifier,
    }})

    challenge = base64.urlsafe_b64encode(hashlib.sha256(code_verifier.encode("ascii")).digest())
    endpoint = endpoints["authorization_endpoint"]
    return endpoint + ("&" if "?" in endpoint else "?") + urlencode({
        "response_type": "code",
        "client_id": server.client_id,
        "redirect_uri": REDIRECT_URI,
        "scope": " ".join(server.scopes or []),
        "state": state,
        "code_challenge": challenge.rstrip(b"=").decode("ascii"),
        "code_challenge_method": "S256",
        "resource": server.resource,
    })


def finish_login(profile_name: str, address: str) -> dict[str, Any]:
    """Turn the address that the browser ended up at into the profile settings of a login. Does not save them."""
    pending = get_profile_config(profile_name).get("sso_pending")
    if not pending:
        raise SsoError("There is no login to finish. Run 'trako auth login --sso' first.")

    answer = _query(address)
    if not secrets.compare_digest(answer.get("state", "").encode(), pending["state"].encode()):
        raise SsoError("This address belongs to another login, or is not complete. "
                       "Use the full address that the latest link led to.")

    # Every answer can be used once.
    update_profile(profile_name, {"sso_pending": None})
    if answer.get("error") == "access_denied":
        raise SsoError("The login was declined.")
    if "code" not in answer:
        raise SsoError(f"The login failed. {LOGIN_AGAIN}")

    status, body = _post(pending["token_endpoint"], {
        "grant_type": "authorization_code",
        "code": answer["code"],
        "redirect_uri": REDIRECT_URI,
        "client_id": pending["client_id"],
        "code_verifier": pending["code_verifier"],
    })
    if status != 200:
        if body.get("error") == "invalid_grant":
            raise SsoError(f"The address has expired or was used before. {LOGIN_AGAIN}")
        raise SsoError(f"The login failed. {LOGIN_AGAIN}")
    return {"base_url": pending["base_url"], **_login_settings(pending, body)}


def _query(address: str) -> dict[str, str]:
    return dict(parse_qsl(urlsplit(address.strip()).query))


# --- The browser on this computer ---------------------------------------------


def has_browser() -> bool:
    # Without a display, Linux may still offer a browser that runs in the terminal.
    if sys.platform.startswith("linux") and not any(
        os.environ.get(name) for name in ("BROWSER", "DISPLAY", "WAYLAND_DISPLAY")
    ):
        return False
    try:
        webbrowser.get()
        return True
    except webbrowser.Error:
        return False


class _RedirectServer(ThreadingHTTPServer):
    # On Windows, reusing an address would let two programs listen on the same port.
    allow_reuse_address = os.name != "nt"


def log_in_with_browser(link: str) -> str | None:
    """Open the link here and return the address that the browser comes back to, or None if there is no way to do so."""
    state = _query(link)["state"]
    answered = threading.Event()
    addresses: list[str] = []

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            expected = urlsplit(self.path).path == REDIRECT_PATH and _query(self.path).get("state") == state
            text = "You can close this page and go back to the terminal." if expected else "Not found"
            self.send_response(200 if expected else 404)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.send_header("Content-Length", str(len(text)))
            self.end_headers()
            self.wfile.write(text.encode("utf-8"))
            if expected:
                addresses.append(self.path)
                answered.set()

        def log_message(self, *args):
            pass  # the address contains the code

    try:
        server = _RedirectServer(("127.0.0.1", REDIRECT_PORT), Handler)
    except OSError:
        return None  # the port is in use
    with server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            if not webbrowser.open(link):
                return None
            deadline = time.monotonic() + BROWSER_TIMEOUT_SECONDS
            # In short steps, because Windows does not notice Ctrl+C during a wait
            while not answered.wait(0.5):
                if time.monotonic() > deadline:
                    raise SsoError(f"Nobody logged in within {BROWSER_TIMEOUT_SECONDS // 60} minutes. {LOGIN_AGAIN}")
        finally:
            server.shutdown()
    return addresses[0]


# --- Staying logged in --------------------------------------------------------


def access_token(profile_name: str) -> str:
    """The access token of an SSO login, renewed if it is about to expire."""
    profile = get_profile_config(profile_name)
    if _is_fresh(profile):
        return profile["token"]
    with config_lock():
        # Another command may have renewed it in the meantime. The auth server ends the login when a refresh token is
        # used twice, so only the one that is stored now can be used.
        profile = get_profile_config(profile_name)
        if _is_fresh(profile):
            return profile["token"]
        return _renew(profile_name, profile.get("sso") or {})


def _is_fresh(profile: dict[str, Any]) -> bool:
    expires_at = (profile.get("sso") or {}).get("expires_at", 0)
    return bool(profile.get("token")) and time.time() < expires_at - RENEW_BEFORE_SECONDS


def _renew(profile_name: str, session: dict[str, Any]) -> str:
    if session.get("refresh_token"):
        status, body = _post(session["token_endpoint"], {
            "grant_type": "refresh_token",
            "refresh_token": session["refresh_token"],
            "client_id": session["client_id"],
            # Without it the new token would not be meant for Trako.
            "resource": session["resource"],
        })
        if status == 200:
            login = _login_settings(session, body)
            update_profile(profile_name, login)
            return login["token"]
        if body.get("error") != "invalid_grant":
            # Too many requests, or a problem of the auth server: the login may still be good.
            raise SsoError(UNREACHABLE)
    update_profile(profile_name, {"token": None, "sso": None})
    raise SsoError(f"Your login has ended. {LOGIN_AGAIN}")


def _login_settings(known: dict[str, Any], tokens: dict[str, Any]) -> dict[str, Any]:
    return {
        "token": tokens["access_token"],
        "sso": {
            "issuer": known["issuer"],
            "client_id": known["client_id"],
            "resource": known["resource"],
            "token_endpoint": known["token_endpoint"],
            "revocation_endpoint": known["revocation_endpoint"],
            "expires_at": int(time.time()) + int(tokens.get("expires_in", 0)),
            # The auth server may keep the old refresh token by not sending a new one.
            "refresh_token": tokens.get("refresh_token") or known.get("refresh_token"),
        },
    }


# --- Logging out --------------------------------------------------------------


def end_login(login: dict[str, Any]) -> bool:
    """End a login on the auth server, given its profile settings. Returns whether that worked."""
    session = login["sso"]
    if not (session["revocation_endpoint"] and session["refresh_token"]):
        return False
    try:
        status, _ = _post(session["revocation_endpoint"], {"token": session["refresh_token"]},
                          {"Authorization": f"Bearer {login['token']}"})
    except SsoError:
        return False
    return status == 200


def log_out(profile_name: str) -> bool:
    """Forget the login, and end it on the auth server. Returns False if it is still open there."""
    with config_lock():
        try:
            # The auth server wants a valid access token to end a login.
            access_token(profile_name)
            ended = end_login(get_profile_config(profile_name))
        except SsoError:
            # Either it has ended already, and then it is no longer in the profile, or the auth server is down.
            ended = not get_profile_config(profile_name).get("sso")
        update_profile(profile_name, {"token": None, "sso": None})
    return ended


# --- Requests to the auth server ----------------------------------------------


def _discover(issuer: str) -> dict[str, Any]:
    status, document = _request("GET", issuer.rstrip("/") + "/.well-known/openid-configuration")
    if status != 200:
        raise SsoError(UNREACHABLE)
    if document.get("issuer") != issuer:
        raise SsoError("The sign-in server is not set up correctly.")
    return document


def _post(url: str, form: dict[str, str], headers: dict[str, str] | None = None) -> tuple[int, dict[str, Any]]:
    return _request("POST", url, body=urlencode(form), headers={
        "Content-Type": "application/x-www-form-urlencoded",
        **(headers or {}),
    })


def _request(method: str, url: str, **kwargs) -> tuple[int, dict[str, Any]]:
    try:
        # Neither repeated nor redirected: a refresh token works once, and is meant for this address only.
        response = https_pool().request(method, url, retries=False, redirect=False,
                                        timeout=REQUEST_TIMEOUT_SECONDS, **kwargs)
        body = json.loads(response.data)
    except SSLError as e:
        raise SsoError(certificate_problem(url, e)) from None
    except HTTPError:
        raise SsoError(UNREACHABLE) from None
    except ValueError:
        body = None
    return response.status, body if isinstance(body, dict) else {}
