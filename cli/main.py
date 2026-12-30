"""Tracko CLI - Typer-based command-line interface."""
import os
import sys

import typer
from .commands import (
    health,
    auth,
    config,
    account,
    category,
    contact,
    user,
    transaction,
    budget,
    currency,
    split,
    stats,
    misc,
    db,
    completion,
    update,
)
from .core.updater import keep_up_to_date

app = typer.Typer(
    name="trako",
    help="Trako CLI - Expense management tool",
    no_args_is_help=True,
    add_completion=True,
)

# Phase 1: Foundation & Core Commands
app.add_typer(health.app, name="health")
app.add_typer(auth.app, name="auth")
app.add_typer(config.app, name="config")

# Phase 2: Resource Management Commands
app.add_typer(account.app, name="account")
app.add_typer(category.app, name="category")
app.add_typer(contact.app, name="contact")
app.add_typer(user.app, name="user")

# Phase 3: Transaction & Financial Commands
app.add_typer(transaction.app, name="transaction")
app.add_typer(budget.app, name="budget")
app.add_typer(currency.app, name="currency")

# Phase 4: Advanced Features
app.add_typer(split.app, name="split")
app.add_typer(stats.app, name="stats")
app.add_typer(misc.exchange_app, name="exchange")
app.add_typer(misc.store_app, name="store")
app.add_typer(db.app, name="db")

# Phase 5: Utilities
app.add_typer(completion.app, name="completion")
app.add_typer(update.app, name="update")


def _may_update() -> bool:
    """Not in between when the user manages updates, or when the shell asks for completions at every Tab."""
    completes = any(name.startswith("_") and name.endswith("_COMPLETE") for name in os.environ)
    return not completes and sys.argv[1:2] != ["update"]


def main():
    """Entry point for the CLI."""
    try:
        app()
    finally:
        if _may_update():
            keep_up_to_date()


if __name__ == "__main__":
    main()
