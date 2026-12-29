"""Authentication commands."""
import sys
from typing import Annotated

import typer
from tracko_sdk.models.login_request import LoginRequest
from tracko_sdk.rest import ApiException
from urllib3.exceptions import MaxRetryError, NewConnectionError

from ..core import sso
from ..core.api import get_config_for_api, get_api_client, handle_api_error
from ..core.config import config_path, get_active_profile_config, get_active_profile_name, update_profile
from ..core.output import print_success, print_error, print_warning, spinner
from ..utils.prompts import prompt

import tracko_sdk


app = typer.Typer(help="Authentication commands")


@app.command()
def login(
    username: Annotated[str | None, typer.Option(
        "--username", "-u", help="Username or email (prompted if not provided)")] = None,
    password: Annotated[str | None, typer.Option(
        "--password", "-p", help="Password (prompted if not provided)")] = None,
    use_sso: Annotated[bool, typer.Option(
        "--sso", help="Log in on the sign-in page of the server, without a Trako password")] = False,
    no_browser: Annotated[bool, typer.Option(
        "--no-browser", help="With --sso: print a link to open on any device, and do not wait")] = False,
):
    """Login to Tracko API.

    On a computer without a browser, --sso prints a link. Open it on any device, log in there, and pass the address
    that the browser ends up at to 'trako auth finish-login'.
    """
    if use_sso or no_browser:
        _login_with_sso(no_browser)
        return

    if not username:
        username = prompt("Username")
    if not password:
        password = prompt("Password", password=True)

    base_url, _ = get_config_for_api(require_token=False)

    try:
        with spinner("Logging in..."):
            with get_api_client(base_url) as client:
                response = tracko_sdk.AuthenticationApi(client).login(
                    LoginRequest(username=username, password=password)
                )

        if not response or not response.token:
            print_error("Login failed: No token received")
            raise typer.Exit(1)

        _save_login({"base_url": base_url, "token": response.token, "sso": None}, username)

    except ApiException as e:
        handle_api_error(e, auth_call=True)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)


@app.command("finish-login")
def finish_login(
    address: Annotated[str, typer.Argument(
        help="The full address, in quotes, that the browser ended up at after the login")],
):
    """Finish a login that 'trako auth login --sso' started without a browser."""
    try:
        with spinner("Logging in..."):
            new_login = sso.finish_login(get_active_profile_name(), address)
            user = _user_of(new_login)
        if user is None:
            # Nobody can use it, so it should not stay open.
            sso.end_login(new_login)
            print_error(
                "Trako did not accept this login. The email address has to be verified on the sign-in server, and "
                "must not belong to a Trako user with another login."
            )
            sys.exit(1)
        _save_login(new_login, user.email or user.name)

    except sso.SsoError as e:
        print_error(str(e))
        sys.exit(1)
    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)


@app.command()
def logout():
    """Logout and clear saved token."""
    active_profile = get_active_profile_name()
    if get_active_profile_config().get("sso"):
        if not sso.log_out(active_profile):
            print_warning("The auth server did not answer, so the login stays open there until it expires.")
    else:
        update_profile(active_profile, {"token": None})
    print_success(f"Logged out from profile '{active_profile}'")


def _login_with_sso(no_browser: bool) -> None:
    base_url, _ = get_config_for_api(require_token=False)
    try:
        with spinner("Contacting the server..."):
            server = _auth_server_of(base_url)
            if server is None:
                print_error("This server has no SSO login. Run 'trako auth login' instead.")
                sys.exit(1)
            link = sso.start_login(get_active_profile_name(), base_url, server)

        address = None
        if not no_browser and sso.has_browser():
            typer.echo(f"Log in with your browser. If it does not open, use this link:\n\n{link}\n")
            address = sso.log_in_with_browser(link)

    except sso.SsoError as e:
        print_error(str(e))
        sys.exit(1)
    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)

    if address:
        finish_login(address)
        return
    # Not with Rich, which would break the link into lines.
    typer.echo(
        f"Open this link on any device and log in:\n\n{link}\n\n"
        f"The browser then goes to an address that starts with {sso.REDIRECT_URI}.\n"
        "That page cannot be shown, which is expected. Copy its full address, and finish the login within 5 minutes:\n\n"
        'trako auth finish-login "<address>"'
    )


def _auth_server_of(base_url: str):
    """The auth server that Trako accepts logins from, or None if there is none."""
    try:
        with get_api_client(base_url) as client:
            return tracko_sdk.AuthenticationApi(client).auth_config().result.external
    except ApiException as e:
        if e.status in (401, 404):
            return None  # an older Trako, which has only its own login
        raise


def _user_of(new_login: dict):
    """The Trako user that a new SSO login belongs to, or None if Trako does not accept it."""
    try:
        with get_api_client(new_login["base_url"], new_login["token"]) as client:
            return tracko_sdk.UsersApi(client).me().result
    except ApiException as e:
        if e.status == 401:
            return None
        raise


def _save_login(settings: dict, user: str) -> None:
    active_profile = get_active_profile_name()
    update_profile(active_profile, settings)
    print_success(f"Logged in successfully as {user}")
    print_success(f"Token saved to profile '{active_profile}' in {config_path()}")
