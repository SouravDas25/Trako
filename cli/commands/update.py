"""Self-update commands for Trako CLI."""
from typing import Annotated

import typer

from ..core.output import console, print_success, print_info, print_error
from ..core.updater import (
    UpdateError,
    check_for_update,
    get_current_version,
    get_latest_version,
    install_latest,
    is_packaged_binary,
)
from ..core.config import set_update_setting

app = typer.Typer(help="Self-update management")


@app.callback(invoke_without_command=True)
def update(
    ctx: typer.Context,
):
    if ctx.invoked_subcommand is None:
        _show_status()


def _show_status():
    current = get_current_version() or "dev"
    latest = get_latest_version()

    if latest:
        if latest == current:
            print_success(f"You are on the latest version ({current})")
        else:
            print_info(f"Current: {current}")
            print_info(f"Latest:  {latest}")
            console.print("\nRun [bold]trako update apply[/bold] to upgrade.")
    else:
        console.print(f"Current version: [bold]{current}[/bold]")
        print_error("Could not check for updates (network error)")


@app.command()
def check():
    """Check if a newer version is available."""
    current = get_current_version()
    if not current:
        print_info("Dev build — update checks are skipped.")
        return

    is_available, latest = check_for_update()
    if is_available:
        print_info(f"Update available: {current} → {latest}")
        console.print("Run [bold]trako update apply[/bold] to upgrade.")
        raise typer.Exit(1)
    elif latest:
        print_success(f"You are on the latest version ({latest})")
    else:
        print_error("Could not check for updates (network error)")


@app.command()
def enable(
    auto_update: Annotated[bool, typer.Option(
        "--auto-update/--no-auto-update", help="Install new versions, or only tell about them")] = True,
):
    """Look for a new version once a day, and install it automatically. This is the default."""
    set_update_setting("auto_update_check", True)
    set_update_setting("auto_update", auto_update)
    if auto_update:
        print_success("Automatic updates enabled.")
    else:
        print_success("You will be told about new versions. Install them with 'trako update apply'.")


@app.command()
def disable():
    """Do not look for new versions, and do not install them automatically."""
    set_update_setting("auto_update_check", False)
    print_success("Automatic updates disabled.")


@app.command()
def apply():
    """Download and install the latest version."""
    if not is_packaged_binary():
        print_error(
            "Self-update is only available for the packaged binary. "
            "For a source or pip install, update via your package manager instead."
        )
        raise typer.Exit(1)

    latest = get_latest_version()
    if not latest:
        print_error("Could not check for updates (network error)")
        raise typer.Exit(1)
    if latest == get_current_version():
        print_success("Already on the latest version.")
        return

    print_info(f"Installing {latest}...")
    try:
        install_latest()
    except UpdateError as e:
        print_error(str(e))
        raise typer.Exit(1)
    print_success(f"Updated to {latest}.")
