"""Stand-in for the external OAuth 2.1 / OIDC server in the E2E tests.

It approves every login at once, but checks what the real server checks: PKCE
S256, the exact redirect URI, the client id, `state`, and the RFC 8707 `resource`
on both the authorization and the refresh request. Refresh tokens rotate, and
using one twice ends the session. Revoking one needs a valid access token.
Whatever a correct client would not send is kept in `violations`, which
run_e2e_test.py expects to be empty at the end.

The tests steer it through /control (see integration_test/external_login_scenarios.dart).
The CLI tests use it too (see cli/tests/test_sso_login.py).
"""
import base64
import hashlib
import json
import secrets
import socket
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qsl, urlencode, urlsplit

import jwt
from cryptography.hazmat.primitives.asymmetric import rsa

PORT = 9400
ISSUER_PATH = "/tenants/e2e"
ISSUER = f"http://localhost:{PORT}{ISSUER_PATH}"
AUDIENCE = "https://tracko.example/api"
CLIENT_ID = "tracko-e2e"
SUBJECT = "e2e-user"
# subject -> (email, whether it is verified). Tracko asks for this at the first login.
USERS = {
    SUBJECT: ("user@example.com", True),
    "new-user": ("new-user@example.com", True),
    "unverified-user": ("unverified@example.com", False),
}
ACCESS_TOKEN_SECONDS = 300
KEY_ID = "e2e"


class OAuthError(Exception):
    def __init__(self, error: str, status: int = 400):
        super().__init__(error)
        self.error = error
        self.status = status


class AuthServer:
    def __init__(self, redirect_uri: str):
        self.redirect_uri = redirect_uri
        self.lock = threading.Lock()
        self.key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        self.codes = {}  # code -> authorization request
        self.sessions = {}  # refresh token -> session, used tokens included
        self.refresh_requests = 0
        self.violations = []

        # Set by the tests through /control
        self.subject = SUBJECT
        self.token_failure = None  # {"status": ..., "error": ...}
        self.refresh_delay = 0
        self.login_delay = 0
        self.access_token_seconds = ACCESS_TOKEN_SECONDS

    def start(self):
        handler = type("Handler", (_Handler,), {"auth": self})
        httpd = ThreadingHTTPServer(("127.0.0.1", PORT), handler)
        threading.Thread(target=httpd.serve_forever, daemon=True).start()
        # Windows tries IPv6 first for "localhost", and waits two seconds when nothing answers there.
        try:
            httpd = _IPv6Server(("::1", PORT), handler)
        except OSError:
            return  # no IPv6 here
        threading.Thread(target=httpd.serve_forever, daemon=True).start()

    def check(self, ok: bool, error: str, problem: str):
        """Refuse a request that a correct client would never send."""
        if not ok:
            self.violations.append(problem)
            raise OAuthError(error)

    # -- protocol ----------------------------------------------------------

    def discovery(self) -> dict:
        # Like the real server, this does not list S256 or public clients.
        return {
            "issuer": ISSUER,
            "authorization_endpoint": f"{ISSUER}/authorize",
            "token_endpoint": f"{ISSUER}/token",
            "jwks_uri": f"{ISSUER}/jwks",
            "userinfo_endpoint": f"{ISSUER}/userinfo",
            "revocation_endpoint": f"{ISSUER}/revoke",
            "response_types_supported": ["code"],
            "subject_types_supported": ["public"],
            "id_token_signing_alg_values_supported": ["RS256"],
        }

    def jwks(self) -> dict:
        key = json.loads(jwt.algorithms.RSAAlgorithm.to_jwk(self.key.public_key()))
        return {"keys": [{"kty": "RSA", "n": key["n"], "e": key["e"],
                          "kid": KEY_ID, "use": "sig", "alg": "RS256"}]}

    def authorize(self, params: dict) -> str:
        """Return the address to send the browser back to."""
        self.check(params.get("client_id") == CLIENT_ID, "invalid_client", "authorize: wrong client_id")
        self.check(params.get("redirect_uri") == self.redirect_uri, "invalid_request",
                   f"authorize: redirect_uri {params.get('redirect_uri')} is not registered")
        self.check(params.get("response_type") == "code", "unsupported_response_type", "authorize: not the code flow")
        self.check(bool(params.get("state")), "invalid_request", "authorize: no state")
        self.check(params.get("code_challenge_method") == "S256" and bool(params.get("code_challenge")),
                   "invalid_request", "authorize: no S256 code challenge")
        self.check(params.get("resource") == AUDIENCE, "invalid_target", "authorize: wrong resource")
        self.check({"openid", "email"} <= set(params.get("scope", "").split()), "invalid_scope",
                   "authorize: no openid or email scope")

        code = secrets.token_urlsafe(24)
        self.codes[code] = {**params, "subject": self.subject}
        return f"{self.redirect_uri}?{urlencode({'code': code, 'state': params['state']})}"

    def token(self, form: dict, has_client_auth: bool) -> dict:
        self.check(not has_client_auth, "invalid_client", "token: a public client must not send credentials")
        self.check(form.get("client_id") == CLIENT_ID, "invalid_client", "token: wrong client_id")
        grant = form.get("grant_type")
        if grant == "refresh_token":
            self.refresh_requests += 1
            self.check(form.get("resource") == AUDIENCE, "invalid_target", "refresh: wrong resource")
        if self.token_failure:
            raise OAuthError(self.token_failure["error"], self.token_failure["status"])
        if grant == "authorization_code":
            return self._exchange_code(form)
        if grant == "refresh_token":
            return self._refresh(form)
        raise OAuthError("unsupported_grant_type")

    def _exchange_code(self, form: dict) -> dict:
        request = self.codes.pop(form.get("code"), None)
        self.check(request is not None, "invalid_grant", "token: unknown or used code")
        self.check(form.get("redirect_uri") == request["redirect_uri"], "invalid_grant", "token: wrong redirect_uri")
        digest = hashlib.sha256(form.get("code_verifier", "").encode("ascii")).digest()
        challenge = base64.urlsafe_b64encode(digest).rstrip(b"=").decode("ascii")
        self.check(challenge == request["code_challenge"], "invalid_grant", "token: PKCE check failed")
        return self._issue({"subject": request["subject"], "scope": request["scope"], "revoked": False})

    def _refresh(self, form: dict) -> dict:
        refresh_token = form.get("refresh_token")
        session = self.sessions.get(refresh_token)
        if session is None or session["revoked"]:
            raise OAuthError("invalid_grant")
        if session["refresh_token"] != refresh_token:
            session["revoked"] = True
            self.check(False, "invalid_grant", "refresh: a refresh token was used twice")
        return self._issue(session)

    def revoke(self, form: dict, authorization: str):
        try:
            jwt.decode(authorization.removeprefix("Bearer "), self.key.public_key(), algorithms=["RS256"],
                       issuer=ISSUER, audience=AUDIENCE)
        except jwt.PyJWTError:
            self.check(False, "invalid_token", "revoke: no valid access token")
        session = self.sessions.get(form.get("token"))
        self.check(session is not None, "invalid_request", "revoke: unknown refresh token")
        session["revoked"] = True

    def userinfo(self, authorization: str) -> dict:
        try:
            claims = jwt.decode(authorization.removeprefix("Bearer "), self.key.public_key(), algorithms=["RS256"],
                                issuer=ISSUER, audience=AUDIENCE)
        except jwt.PyJWTError:
            raise OAuthError("invalid_token", 401)
        email, verified = USERS[claims["sub"]]
        return {"sub": claims["sub"], "name": "E2E User", "email": email, "email_verified": verified}

    def _issue(self, session: dict) -> dict:
        session["refresh_token"] = secrets.token_urlsafe(32)
        self.sessions[session["refresh_token"]] = session
        return {
            "access_token": self.access_token(session["subject"], self.access_token_seconds),
            "token_type": "Bearer",
            "expires_in": self.access_token_seconds,
            "refresh_token": session["refresh_token"],
            "scope": session["scope"],
        }

    def access_token(self, subject: str, lifetime: int) -> str:
        expires = int(time.time()) + lifetime
        claims = {
            "iss": ISSUER,
            "sub": subject,
            "aud": AUDIENCE,
            "client_id": CLIENT_ID,
            "iat": expires - ACCESS_TOKEN_SECONDS,
            "exp": expires,
            "jti": secrets.token_urlsafe(12),
        }
        return jwt.encode(claims, self.key, algorithm="RS256", headers={"kid": KEY_ID, "typ": "at+jwt"})

    # -- test control ------------------------------------------------------

    def control(self, settings: dict):
        self.subject = settings.get("subject", self.subject)
        self.token_failure = settings.get("token_failure", self.token_failure)
        self.refresh_delay = settings.get("refresh_delay", self.refresh_delay)
        self.login_delay = settings.get("login_delay", self.login_delay)
        self.access_token_seconds = settings.get("access_token_seconds", self.access_token_seconds)
        if settings.get("revoke_sessions"):
            for session in self.sessions.values():
                session["revoked"] = True

    def status(self) -> dict:
        return {
            "refresh_requests": self.refresh_requests,
            "open_sessions": len({id(s) for s in self.sessions.values() if not s["revoked"]}),
            "violations": self.violations,
            # Older than any clock skew the backend allows for
            "expired_access_token": self.access_token(self.subject, -3600),
        }


class _IPv6Server(ThreadingHTTPServer):
    address_family = socket.AF_INET6


class _Handler(BaseHTTPRequestHandler):
    auth: AuthServer

    def do_GET(self):
        url = urlsplit(self.path)
        with self.auth.lock:
            if url.path == f"{ISSUER_PATH}/.well-known/openid-configuration":
                self._send(200, self.auth.discovery(), allow_origin="*")
            elif url.path == f"{ISSUER_PATH}/jwks":
                self._send(200, self.auth.jwks())
            elif url.path == f"{ISSUER_PATH}/authorize":
                try:
                    location = self.auth.authorize(dict(parse_qsl(url.query)))
                except OAuthError as e:
                    self._send(e.status, {"error": e.error})
                else:
                    self._send(302, None, location=location)
            elif url.path == f"{ISSUER_PATH}/userinfo":
                try:
                    self._send(200, self.auth.userinfo(self.headers.get("Authorization", "")))
                except OAuthError as e:
                    self._send(e.status, {"error": e.error})
            elif url.path == "/control":
                self._send(200, self.auth.status(), allow_origin="*")
            else:
                self._send(404, {"error": "not_found"})

    def do_POST(self):
        path = urlsplit(self.path).path
        body = self.rfile.read(int(self.headers.get("Content-Length", 0))).decode("utf-8")
        if path == "/control":
            with self.auth.lock:
                self.auth.control(json.loads(body))
            self._send(200, {}, allow_origin="*")
        elif path == f"{ISSUER_PATH}/token":
            form = dict(parse_qsl(body))
            try:
                with self.auth.lock:
                    status, reply = 200, self.auth.token(form, "Authorization" in self.headers)
            except OAuthError as e:
                status, reply = e.status, {"error": e.error}
            if form.get("grant_type") == "refresh_token":
                # The token is already used up here, so a second refresh in this time is a reuse.
                time.sleep(self.auth.refresh_delay)
            else:
                time.sleep(self.auth.login_delay)
            self._send(status, reply, allow_origin=self._app_origin())
        elif path == f"{ISSUER_PATH}/revoke":
            try:
                with self.auth.lock:
                    self.auth.revoke(dict(parse_qsl(body)), self.headers.get("Authorization", ""))
                status, reply = 200, {}
            except OAuthError as e:
                status, reply = e.status, {"error": e.error}
            self._send(status, reply, allow_origin=self._app_origin())
        else:
            self._send(404, {"error": "not_found"})

    def do_OPTIONS(self):
        origin = "*" if self.path == "/control" else self._app_origin()
        self._send(204, None, allow_origin=origin)

    def _app_origin(self) -> str:
        """The token and revocation endpoints only answer pages on the origin of the registered redirect URI."""
        redirect = urlsplit(self.auth.redirect_uri)
        return f"{redirect.scheme}://{redirect.netloc}"

    def _send(self, status: int, body, allow_origin: str = None, location: str = None):
        content = b"" if body is None else json.dumps(body).encode("utf-8")
        self.send_response(status)
        if allow_origin:
            self.send_header("Access-Control-Allow-Origin", allow_origin)
            self.send_header("Access-Control-Allow-Headers", "content-type, authorization")
        if location:
            self.send_header("Location", location)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(content)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(content)

    def log_message(self, *args):
        pass  # request lines contain codes
