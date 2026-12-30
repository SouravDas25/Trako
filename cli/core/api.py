import json
import os
import sys
from contextlib import contextmanager

# Use installed tracko_sdk if available, otherwise fall back to local ../sdk/ for development.
try:
    import tracko_sdk as _probe  # noqa: F401
    del _probe
except ImportError:
    _SDK_PATH = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "sdk"))
    if os.path.isdir(_SDK_PATH) and _SDK_PATH not in sys.path:
        sys.path.insert(0, _SDK_PATH)

from urllib3.exceptions import HTTPError, MaxRetryError, SSLError

import tracko_sdk
from tracko_sdk.rest import ApiException

from . import sso
from .config import DEFAULT_BASE_URL, get_active_profile_config, get_active_profile_name, update_profile
from .output import print_error
from .tls import certificate_problem, https_pool


def get_config_for_api(require_token: bool = True) -> tuple[str, str | None]:
    """Read base_url and token from the active profile. Exits if token is missing and required.

    Renews the token of an SSO login when it is about to expire.
    """
    config = get_active_profile_config()
    base_url = config.get("base_url", DEFAULT_BASE_URL)
    token = config.get("token")
    if require_token and config.get("sso"):
        try:
            token = sso.access_token(get_active_profile_name())
        except sso.SsoError as e:
            print_error(str(e))
            sys.exit(1)
    if require_token and not token:
        print_error("Not logged in. Run 'trako auth login', or 'trako auth login --sso', first.")
        sys.exit(1)
    return base_url, token


@contextmanager
def get_api_client(base_url: str, token: str | None = None):
    """Context manager that yields a configured SDK ApiClient. Exits if the server's certificate is not trusted."""
    config = tracko_sdk.Configuration(host=base_url.rstrip("/"))
    config.access_token = token
    with tracko_sdk.ApiClient(config) as client:
        client.rest_client.pool_manager = https_pool()
        try:
            yield client
        except MaxRetryError as e:
            if not isinstance(e.reason, SSLError):
                raise
            print_error(certificate_problem(base_url, e.reason))
            sys.exit(1)


def unwrap_envelope(response):
    """Extract .result from SDK envelope wrappers, pass through non-envelope responses."""
    if hasattr(response, 'result'):
        return response.result
    return response


def _is_logged_in() -> bool:
    """Whether the server still accepts the token of the active profile. Assumes so if it cannot tell."""
    config = get_active_profile_config()
    try:
        with get_api_client(config.get("base_url", DEFAULT_BASE_URL), config.get("token")) as client:
            tracko_sdk.UsersApi(client).me()
    except ApiException as e:
        return e.status != 401
    except (HTTPError, OSError):
        pass
    return True


def handle_api_error(e: ApiException, auth_call: bool = False) -> None:
    """Print an appropriate error message for an ApiException and exit."""
    # The server also answers 401 for things that belong to someone else, or do not exist.
    if e.status == 401 and not auth_call and _is_logged_in():
        print_error("Not allowed: This does not exist, or you have no access to it. Check the IDs.")
        sys.exit(1)

    if e.status == 401 and not auth_call:
        print_error("Unauthorized: Your token has expired or is invalid.")
        update_profile(get_active_profile_name(), {"token": None})
        if get_active_profile_config().get("sso"):
            # The next command gets a new token.
            print_error("Try again. If that does not help, run 'trako auth login --sso'.")
        else:
            print_error("Token cleared. Run 'trako auth login' again.")
        sys.exit(1)

    if e.status == 401 and auth_call:
        print_error("Invalid credentials.")
        sys.exit(1)

    if e.status == 404 and auth_call:
        print_error("This server has no password login. Run 'trako auth login --sso' instead.")
        sys.exit(1)

    if e.status == 400:
        print_error("Bad request: Invalid input.")
        _print_body_message(e.body)
        sys.exit(1)

    if e.status == 404:
        print_error("Not found: The requested resource does not exist.")
        sys.exit(1)

    if e.status >= 500:
        print_error(f"Server error ({e.status}).")
        _print_body_message(e.body)
        sys.exit(1)

    print_error(f"API error ({e.status}): {e.reason}")
    sys.exit(1)


def _print_body_message(body: str | None) -> None:
    """Extract and print the 'message' field from a JSON response body."""
    if not body:
        return
    try:
        msg = json.loads(body).get("message")
        if msg:
            print_error(f"Details: {msg}")
    except (json.JSONDecodeError, TypeError):
        print_error(f"Details: {body}")



