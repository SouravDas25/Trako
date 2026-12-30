"""Commands about the current user."""
import sys

import typer
from tracko_sdk.rest import ApiException
from urllib3.exceptions import MaxRetryError, NewConnectionError

from ..core.api import get_config_for_api, get_api_client, unwrap_envelope, handle_api_error
from ..core.output import console, print_json, print_error, spinner

import tracko_sdk


app = typer.Typer(help="Current user")


@app.command()
def me(raw: bool = typer.Option(False, "--raw", help="Output raw JSON")):
    """Get current user info."""
    base_url, token = get_config_for_api()

    try:
        with spinner("Fetching user info..."):
            with get_api_client(base_url, token) as client:
                result = unwrap_envelope(tracko_sdk.UsersApi(client).me())

        if raw:
            print_json(result)
        else:
            console.print(f"[cyan]Name:[/cyan] {result.name or ''}")
            console.print(f"[cyan]Email:[/cyan] {result.email or ''}")
            console.print(f"[cyan]Phone:[/cyan] {result.phone_no or ''}")
            console.print(f"[cyan]Base Currency:[/cyan] {result.base_currency or ''}")

    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)
