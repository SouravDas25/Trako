"""Transaction management commands."""
import builtins
import sys

import typer
from typing import Optional
from datetime import datetime
import csv
from rich.progress import Progress, BarColumn, TextColumn, TimeRemainingColumn

from tracko_sdk.models.transaction_request import TransactionRequest
from tracko_sdk.rest import ApiException
from urllib3.exceptions import MaxRetryError, NewConnectionError

from ..core.api import get_config_for_api, get_api_client, unwrap_envelope, handle_api_error
from ..core.output import console, create_table, print_json, print_success, print_error, spinner
from ..utils.prompts import confirm

import tracko_sdk


app = typer.Typer(help="Transaction management")


def _parse_type(type_str: str) -> str:
    """Map type to API enum."""
    if type_str.lower() in {"expense", "debit", "dr", "d"}:
        return "1"
    if type_str.lower() in {"income", "credit", "cr", "c"}:
        return "2"
    if type_str.lower() in {"transfer", "tr", "t"}:
        return "3"
    return type_str


def _require_type(client, id: int, expected: str):
    """Return the transaction. Stop if it is not an expense or income as expected: the update would turn it into one."""
    transaction = unwrap_envelope(tracko_sdk.TransactionsApi(client).get_by_id(id=id))
    if transaction.linked_transaction_id:
        actual = "transfer"
    else:
        actual = "income" if transaction.transaction_type == 2 else "expense"
    if actual != expected:
        print_error(f"Transaction {id} is not an {expected}. Use 'trako transaction update-{actual}' to change it")
        raise typer.Exit(1)
    return transaction


def _changes_amount(transaction, amount: float | None, currency: str | None, exchange_rate: float | None) -> bool:
    """Whether the update changes what the transaction costs in the base currency."""
    if currency is not None and exchange_rate is None and transaction.exchange_rate != 1:
        return True  # The server looks up the rate again
    return (amount not in (None, transaction.original_amount)
            or currency not in (None, transaction.original_currency)
            or exchange_rate not in (None, transaction.exchange_rate))


def _require_adjustable_splits(client, id: int) -> None:
    """Stop if a split cannot follow a new amount. The server only adjusts open splits by weight."""
    splits = unwrap_envelope(tracko_sdk.SplitsApi(client).get_by_transaction_id(transaction_id=id)) or []
    stuck = [str(s.id) for s in splits if s.is_settled or not s.weight]
    if stuck:
        print_error(f"The amount cannot change: split {', '.join(stuck)} is settled or has a fixed amount. "
                    "Delete it with 'trako split delete', update the expense, and create it again")
        raise typer.Exit(1)


@app.command()
def list(
    month: Optional[int] = typer.Option(None, "--month", help="Month (1-12)"),
    year: Optional[int] = typer.Option(None, "--year", help="Year"),
    page: Optional[int] = typer.Option(None, "--page", help="Page number"),
    size: Optional[int] = typer.Option(None, "--size", help="Page size"),
    raw: bool = typer.Option(False, "--raw", help="Output raw JSON"),
):
    """List transactions."""
    base_url, token = get_config_for_api()

    try:
        with spinner("Fetching transactions..."):
            with get_api_client(base_url, token) as client:
                result = unwrap_envelope(tracko_sdk.TransactionsApi(client).get_all1(
                    month=month, year=year, page=page, size=size
                ))

        if result is None:
            raise typer.Exit(1)

        if raw:
            print_json(result)
        else:
            transactions = result.transactions if hasattr(result, 'transactions') else []

            if transactions:
                table = create_table(title="Transactions")
                table.add_column("ID", justify="right", style="cyan")
                table.add_column("Date", style="yellow")
                table.add_column("Name", style="green")
                table.add_column("Amount", justify="right", style="magenta")
                table.add_column("Type", style="blue")

                for txn in transactions:
                    table.add_row(
                        str(txn.id or ""),
                        str(txn.var_date)[:10] if txn.var_date else "",
                        str(txn.name or ""),
                        f"{float(txn.amount or 0):.2f}",
                        str(txn.transaction_type or "")
                    )
                console.print(table)
                page_num = result.page if hasattr(result, 'page') else 0
                total_pages = result.total_pages if hasattr(result, 'total_pages') else 0
                console.print(f"\n[dim]Page {page_num} of {total_pages}[/dim]")
            else:
                print_error("No transactions found")

    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)


@app.command()
def add_expense(
    amount: float = typer.Option(..., "--amount", "-a", help="Amount"),
    name: str = typer.Option(..., "--name", "-n", help="Expense name"),
    currency: str = typer.Option(..., "--currency", help="Currency code"),
    account_id: Optional[int] = typer.Option(None, "--account-id", help="Account ID"),
    account_name: Optional[str] = typer.Option(None, "--account-name", help="Account name"),
    category_id: Optional[int] = typer.Option(None, "--category-id", help="Category ID"),
    category_name: Optional[str] = typer.Option(None, "--category-name", help="Category name"),
    comments: Optional[str] = typer.Option(None, "--comments", "-c", help="Comments"),
    date: Optional[str] = typer.Option(None, "--date", help="Date (YYYY-MM-DD)"),
    exchange_rate: Optional[float] = typer.Option(None, "--exchange-rate", help="Exchange rate"),
    raw: bool = typer.Option(False, "--raw", help="Output raw JSON"),
):
    """Create a new expense."""
    base_url, token = get_config_for_api()

    try:
        with get_api_client(base_url, token) as client:
            # Resolve account
            if not account_id and not account_name:
                print_error("Either --account-id or --account-name is required")
                raise typer.Exit(1)
            if account_name:
                accounts = unwrap_envelope(tracko_sdk.AccountsApi(client).get_all6()) or []
                account = next((a for a in accounts if a.name.lower() == account_name.lower()), None)
                if not account:
                    print_error(f"Account '{account_name}' not found")
                    raise typer.Exit(1)
                account_id = account.id

            # Resolve category
            if not category_id and not category_name:
                print_error("Either --category-id or --category-name is required")
                raise typer.Exit(1)
            if category_name:
                categories = unwrap_envelope(tracko_sdk.CategoriesApi(client).get_all5()) or []
                category = next((c for c in categories if c.name.lower() == category_name.lower()), None)
                if not category:
                    print_error(f"Category '{category_name}' not found")
                    raise typer.Exit(1)
                category_id = category.id

            txn_date = datetime.strptime(date, "%Y-%m-%d") if date else datetime.now()

            req = TransactionRequest(
                account_id=account_id,
                category_id=category_id,
                original_amount=amount,
                transaction_type="1",
                name=name,
                comments=comments,
                date=txn_date,
                original_currency=currency,
                exchange_rate=exchange_rate
            )

        with spinner(f"Creating expense '{name}'..."):
            with get_api_client(base_url, token) as client:
                result = unwrap_envelope(tracko_sdk.TransactionsApi(client).create1(req))

        if raw:
            print_json(result)
        else:
            print_success(f"Expense '{name}' created successfully")
            print_json(result)

    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)


@app.command()
def add_income(
    amount: float = typer.Option(..., "--amount", "-a", help="Amount"),
    name: str = typer.Option(..., "--name", "-n", help="Income name"),
    currency: str = typer.Option(..., "--currency", help="Currency code"),
    account_id: Optional[int] = typer.Option(None, "--account-id", help="Account ID"),
    account_name: Optional[str] = typer.Option(None, "--account-name", help="Account name"),
    category_id: Optional[int] = typer.Option(None, "--category-id", help="Category ID"),
    category_name: Optional[str] = typer.Option(None, "--category-name", help="Category name"),
    comments: Optional[str] = typer.Option(None, "--comments", "-c", help="Comments"),
    date: Optional[str] = typer.Option(None, "--date", help="Date (YYYY-MM-DD)"),
    exchange_rate: Optional[float] = typer.Option(None, "--exchange-rate", help="Exchange rate"),
    raw: bool = typer.Option(False, "--raw", help="Output raw JSON"),
):
    """Create a new income."""
    base_url, token = get_config_for_api()

    try:
        with get_api_client(base_url, token) as client:
            # Resolve account
            if not account_id and not account_name:
                print_error("Either --account-id or --account-name is required")
                raise typer.Exit(1)
            if account_name:
                accounts = unwrap_envelope(tracko_sdk.AccountsApi(client).get_all6()) or []
                account = next((a for a in accounts if a.name.lower() == account_name.lower()), None)
                if not account:
                    print_error(f"Account '{account_name}' not found")
                    raise typer.Exit(1)
                account_id = account.id

            # Resolve category
            if not category_id and not category_name:
                print_error("Either --category-id or --category-name is required")
                raise typer.Exit(1)
            if category_name:
                categories = unwrap_envelope(tracko_sdk.CategoriesApi(client).get_all5()) or []
                category = next((c for c in categories if c.name.lower() == category_name.lower()), None)
                if not category:
                    print_error(f"Category '{category_name}' not found")
                    raise typer.Exit(1)
                category_id = category.id

            txn_date = datetime.strptime(date, "%Y-%m-%d") if date else datetime.now()

            req = TransactionRequest(
                account_id=account_id,
                category_id=category_id,
                original_amount=amount,
                transaction_type="2",
                name=name,
                comments=comments,
                date=txn_date,
                original_currency=currency,
                exchange_rate=exchange_rate
            )

        with spinner(f"Creating income '{name}'..."):
            with get_api_client(base_url, token) as client:
                result = unwrap_envelope(tracko_sdk.TransactionsApi(client).create1(req))

        if raw:
            print_json(result)
        else:
            print_success(f"Income '{name}' created successfully")
            print_json(result)

    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)


@app.command()
def add_transfer(
    amount: float = typer.Option(..., "--amount", "-a", help="Transfer amount"),
    currency: str = typer.Option(..., "--currency", help="Currency code"),
    from_account_id: Optional[int] = typer.Option(None, "--from-account-id", help="Source account ID"),
    from_account_name: Optional[str] = typer.Option(None, "--from-account-name", help="Source account name"),
    to_account_id: Optional[int] = typer.Option(None, "--to-account-id", help="Destination account ID"),
    to_account_name: Optional[str] = typer.Option(None, "--to-account-name", help="Destination account name"),
    name: Optional[str] = typer.Option(None, "--name", "-n", help="Transfer description"),
    comments: Optional[str] = typer.Option(None, "--comments", "-c", help="Comments"),
    date: Optional[str] = typer.Option(None, "--date", help="Date (YYYY-MM-DD)"),
    exchange_rate: Optional[float] = typer.Option(None, "--exchange-rate", help="Exchange rate"),
    raw: bool = typer.Option(False, "--raw", help="Output raw JSON"),
):
    """Create a transfer between accounts."""
    base_url, token = get_config_for_api()

    try:
        with get_api_client(base_url, token) as client:
            # Resolve from account
            if not from_account_id and not from_account_name:
                print_error("Either --from-account-id or --from-account-name is required")
                raise typer.Exit(1)
            if from_account_name:
                accounts = unwrap_envelope(tracko_sdk.AccountsApi(client).get_all6()) or []
                account = next((a for a in accounts if a.name.lower() == from_account_name.lower()), None)
                if not account:
                    print_error(f"Account '{from_account_name}' not found")
                    raise typer.Exit(1)
                from_account_id = account.id

            # Resolve to account
            if not to_account_id and not to_account_name:
                print_error("Either --to-account-id or --to-account-name is required")
                raise typer.Exit(1)
            if to_account_name:
                accounts = unwrap_envelope(tracko_sdk.AccountsApi(client).get_all6()) or []
                account = next((a for a in accounts if a.name.lower() == to_account_name.lower()), None)
                if not account:
                    print_error(f"Account '{to_account_name}' not found")
                    raise typer.Exit(1)
                to_account_id = account.id

            if from_account_id == to_account_id:
                print_error("Source and destination accounts must be different")
                raise typer.Exit(1)

            txn_date = datetime.strptime(date, "%Y-%m-%d") if date else datetime.now()

            req = TransactionRequest(
                account_id=from_account_id,
                to_account_id=to_account_id,
                original_amount=amount,
                transaction_type="3",
                name=name or f"Transfer to account {to_account_id}",
                comments=comments,
                date=txn_date,
                original_currency=currency,
                exchange_rate=exchange_rate
            )

        with spinner("Creating transfer..."):
            with get_api_client(base_url, token) as client:
                result = unwrap_envelope(tracko_sdk.TransactionsApi(client).create1(req))

        if raw:
            print_json(result)
        else:
            print_success(f"Transfer of {amount} created successfully")
            print_json(result)

    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)


@app.command()
def get(
    id: int = typer.Argument(..., help="Transaction ID"),
    raw: bool = typer.Option(False, "--raw", help="Output raw JSON"),
):
    """Get transaction by ID."""
    base_url, token = get_config_for_api()

    try:
        with spinner(f"Fetching transaction {id}..."):
            with get_api_client(base_url, token) as client:
                result = unwrap_envelope(tracko_sdk.TransactionsApi(client).get_by_id(id=id))

        print_json(result)

    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)


@app.command()
def update_expense(
    id: int = typer.Argument(..., help="Transaction ID"),
    account_id: Optional[int] = typer.Option(None, "--account-id", help="Account ID"),
    category_id: Optional[int] = typer.Option(None, "--category-id", help="Category ID"),
    amount: Optional[float] = typer.Option(None, "--amount", "-a", help="Amount"),
    name: Optional[str] = typer.Option(None, "--name", "-n", help="Expense name"),
    comments: Optional[str] = typer.Option(None, "--comments", "-c", help="Comments"),
    date: Optional[str] = typer.Option(None, "--date", help="Date (YYYY-MM-DD)"),
    currency: Optional[str] = typer.Option(None, "--currency", help="Currency code"),
    exchange_rate: Optional[float] = typer.Option(None, "--exchange-rate", help="Exchange rate"),
    raw: bool = typer.Option(False, "--raw", help="Output raw JSON"),
):
    """Update an expense."""
    base_url, token = get_config_for_api()

    try:
        txn_date = datetime.strptime(date, "%Y-%m-%d") if date else None

        req = TransactionRequest(
            account_id=account_id,
            category_id=category_id,
            original_amount=amount,
            transaction_type="1",
            name=name,
            comments=comments,
            date=txn_date,
            original_currency=currency,
            exchange_rate=exchange_rate
        )

        with spinner(f"Updating expense {id}..."):
            with get_api_client(base_url, token) as client:
                transaction = _require_type(client, id, "expense")
                if _changes_amount(transaction, amount, currency, exchange_rate):
                    _require_adjustable_splits(client, id)
                result = unwrap_envelope(tracko_sdk.TransactionsApi(client).update(id=id, transaction_request=req))

        if raw:
            print_json(result)
        else:
            print_success(f"Expense {id} updated successfully")
            print_json(result)

    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)


@app.command()
def update_income(
    id: int = typer.Argument(..., help="Transaction ID"),
    account_id: Optional[int] = typer.Option(None, "--account-id", help="Account ID"),
    category_id: Optional[int] = typer.Option(None, "--category-id", help="Category ID"),
    amount: Optional[float] = typer.Option(None, "--amount", "-a", help="Amount"),
    name: Optional[str] = typer.Option(None, "--name", "-n", help="Income name"),
    comments: Optional[str] = typer.Option(None, "--comments", "-c", help="Comments"),
    date: Optional[str] = typer.Option(None, "--date", help="Date (YYYY-MM-DD)"),
    currency: Optional[str] = typer.Option(None, "--currency", help="Currency code"),
    exchange_rate: Optional[float] = typer.Option(None, "--exchange-rate", help="Exchange rate"),
    raw: bool = typer.Option(False, "--raw", help="Output raw JSON"),
):
    """Update an income."""
    base_url, token = get_config_for_api()

    try:
        txn_date = datetime.strptime(date, "%Y-%m-%d") if date else None

        req = TransactionRequest(
            account_id=account_id,
            category_id=category_id,
            original_amount=amount,
            transaction_type="2",
            name=name,
            comments=comments,
            date=txn_date,
            original_currency=currency,
            exchange_rate=exchange_rate
        )

        with spinner(f"Updating income {id}..."):
            with get_api_client(base_url, token) as client:
                _require_type(client, id, "income")
                result = unwrap_envelope(tracko_sdk.TransactionsApi(client).update(id=id, transaction_request=req))

        if raw:
            print_json(result)
        else:
            print_success(f"Income {id} updated successfully")
            print_json(result)

    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)


@app.command()
def update_transfer(
    id: int = typer.Argument(..., help="Transaction ID"),
    from_account_id: Optional[int] = typer.Option(None, "--from-account-id", help="Source account ID"),
    to_account_id: Optional[int] = typer.Option(None, "--to-account-id", help="Destination account ID"),
    amount: Optional[float] = typer.Option(None, "--amount", "-a", help="Transfer amount"),
    currency: Optional[str] = typer.Option(None, "--currency", help="Currency code"),
    name: Optional[str] = typer.Option(None, "--name", "-n", help="Transfer description"),
    comments: Optional[str] = typer.Option(None, "--comments", "-c", help="Comments"),
    date: Optional[str] = typer.Option(None, "--date", help="Date (YYYY-MM-DD)"),
    exchange_rate: Optional[float] = typer.Option(None, "--exchange-rate", help="Exchange rate"),
    raw: bool = typer.Option(False, "--raw", help="Output raw JSON"),
):
    """Update a transfer.

    Passing --exchange-rate on its own re-rates the transfer without touching its currency,
    and without consulting the live rate provider. Passing --currency without --exchange-rate
    re-resolves the rate from the provider instead, overwriting any hand-set rate.
    """
    base_url, token = get_config_for_api()

    try:
        txn_date = datetime.strptime(date, "%Y-%m-%d") if date else None

        req = TransactionRequest(
            from_account_id=from_account_id,
            to_account_id=to_account_id,
            original_amount=amount,
            transaction_type="3",
            name=name,
            comments=comments,
            date=txn_date,
            original_currency=currency,
            exchange_rate=exchange_rate
        )

        with spinner(f"Updating transfer {id}..."):
            with get_api_client(base_url, token) as client:
                result = unwrap_envelope(tracko_sdk.TransactionsApi(client).update(id=id, transaction_request=req))

        if raw:
            print_json(result)
        else:
            print_success(f"Transfer {id} updated successfully")
            print_json(result)

    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)


@app.command()
def delete(
    id: int = typer.Argument(..., help="Transaction ID"),
):
    """Delete a transaction (moves it to the recycle bin; restore with 'transaction trash')."""
    if not confirm(f"Delete transaction {id}?", default=False):
        print_error("Cancelled")
        raise typer.Exit(1)

    base_url, token = get_config_for_api()

    try:
        with spinner(f"Deleting transaction {id}..."):
            with get_api_client(base_url, token) as client:
                unwrap_envelope(tracko_sdk.TransactionsApi(client).delete(id=id))

        print_success(f"Transaction {id} deleted (moved to the recycle bin)")
        console.print("[dim]Restore it with: tracko transaction trash[/dim]")

    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)


@app.command()
def trash(
    raw: bool = typer.Option(False, "--raw", help="Output raw JSON"),
):
    """List deleted transactions (recycle bin). Restore one with 'transaction revert <history-id>'."""
    base_url, token = get_config_for_api()

    try:
        with spinner("Fetching recycle bin..."):
            with get_api_client(base_url, token) as client:
                result = unwrap_envelope(tracko_sdk.TransactionHistoryApi(client).get_trash())

        entries = result or []
        if raw:
            print_json(entries)
            return

        if not entries:
            print_error("Recycle bin is empty")
            return

        table = create_table(title="Recycle Bin")
        table.add_column("History ID", justify="right", style="cyan")
        table.add_column("Txn ID", justify="right", style="dim")
        table.add_column("Deleted At", style="yellow")
        table.add_column("Name", style="green")
        table.add_column("Amount", justify="right", style="magenta")

        for e in entries:
            table.add_row(
                str(e.id or ""),
                str(e.transaction_id or ""),
                str(e.changed_at)[:19] if e.changed_at else "",
                str(e.name or ""),
                f"{float(e.amount or 0):.2f}",
            )
        console.print(table)
        console.print("\n[dim]Restore with: tracko transaction revert <History ID>[/dim]")

    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)


@app.command()
def history(
    id: int = typer.Argument(..., help="Transaction ID"),
    raw: bool = typer.Option(False, "--raw", help="Output raw JSON"),
):
    """Show a transaction's change history (create/edit/delete/revert)."""
    base_url, token = get_config_for_api()

    try:
        with spinner(f"Fetching history for transaction {id}..."):
            with get_api_client(base_url, token) as client:
                result = unwrap_envelope(tracko_sdk.TransactionHistoryApi(client).get_history(id=id))

        entries = result or []
        if raw:
            print_json(entries)
            return

        if not entries:
            print_error("No history found for this transaction")
            return

        table = create_table(title=f"History for transaction {id}")
        table.add_column("History ID", justify="right", style="cyan")
        table.add_column("When", style="yellow")
        table.add_column("Change", style="blue")
        table.add_column("Name", style="green")
        table.add_column("Amount", justify="right", style="magenta")

        for e in entries:
            table.add_row(
                str(e.id or ""),
                str(e.changed_at)[:19] if e.changed_at else "",
                str(e.operation or ""),
                str(e.name or ""),
                f"{float(e.amount or 0):.2f}",
            )
        console.print(table)
        console.print("\n[dim]Roll back with: tracko transaction revert <History ID>[/dim]")

    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)


@app.command()
def revert(
    history_id: int = typer.Argument(..., help="History entry ID (from 'transaction history' or 'transaction trash')"),
):
    """Revert a transaction to a history snapshot: undo an edit, or restore a deleted transaction."""
    if not confirm(f"Revert to history entry {history_id}?", default=False):
        print_error("Cancelled")
        raise typer.Exit(1)

    base_url, token = get_config_for_api()

    try:
        with spinner(f"Reverting history entry {history_id}..."):
            with get_api_client(base_url, token) as client:
                unwrap_envelope(tracko_sdk.TransactionHistoryApi(client).revert(history_id=history_id))

        print_success(f"Reverted history entry {history_id} successfully")

    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)


@app.command()
def summary(
    start_date: Optional[str] = typer.Option(None, "--start-date", help="Start date (YYYY-MM-DD)"),
    end_date: Optional[str] = typer.Option(None, "--end-date", help="End date (YYYY-MM-DD)"),
    account_ids: Optional[str] = typer.Option(None, "--account-ids", help="Comma-separated account IDs"),
    include_rollover: bool = typer.Option(False, "--include-rollover", help="Include rollover"),
    raw: bool = typer.Option(False, "--raw", help="Output raw JSON"),
):
    """Get transaction summary."""
    base_url, token = get_config_for_api()

    try:
        start = datetime.strptime(start_date, "%Y-%m-%d") if start_date else None
        end = datetime.strptime(end_date, "%Y-%m-%d") if end_date else None

        with spinner("Fetching summary..."):
            with get_api_client(base_url, token) as client:
                result = unwrap_envelope(tracko_sdk.TransactionsApi(client).get_my_summary(
                    start_date=start,
                    end_date=end,
                    account_ids=account_ids,
                    include_rollover=include_rollover if include_rollover else None
                ))

        print_json(result)

    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)


@app.command()
def total_income(
    start_date: str = typer.Option(..., "--start-date", help="Start date (YYYY-MM-DD)"),
    end_date: str = typer.Option(..., "--end-date", help="End date (YYYY-MM-DD)"),
    raw: bool = typer.Option(False, "--raw", help="Output raw JSON"),
):
    """Get total income."""
    base_url, token = get_config_for_api()

    try:
        start = datetime.strptime(start_date, "%Y-%m-%d")
        end = datetime.strptime(end_date, "%Y-%m-%d")

        with spinner("Calculating total income..."):
            with get_api_client(base_url, token) as client:
                result = unwrap_envelope(tracko_sdk.TransactionsApi(client).get_my_total_income(
                    start_date=start, end_date=end
                ))

        print_json(result)

    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)


@app.command()
def total_expense(
    start_date: str = typer.Option(..., "--start-date", help="Start date (YYYY-MM-DD)"),
    end_date: str = typer.Option(..., "--end-date", help="End date (YYYY-MM-DD)"),
    raw: bool = typer.Option(False, "--raw", help="Output raw JSON"),
):
    """Get total expense."""
    base_url, token = get_config_for_api()

    try:
        start = datetime.strptime(start_date, "%Y-%m-%d")
        end = datetime.strptime(end_date, "%Y-%m-%d")

        with spinner("Calculating total expense..."):
            with get_api_client(base_url, token) as client:
                result = unwrap_envelope(tracko_sdk.TransactionsApi(client).get_my_total_expense(
                    start_date=start, end_date=end
                ))

        print_json(result)

    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)


@app.command()
def import_csv(
    file: str = typer.Option(..., "--file", "-f", help="CSV file path"),
    currency: str = typer.Option("INR", "--currency", help="Currency code for rows without one"),
):
    """Import transactions from CSV file.

    CSV columns: date, amount, type, category, account, currency, name, comments.
    'category' and 'account' should contain names (e.g. FOOD, Cash).
    Rows without a 'currency' use the one from --currency, or INR.
    """
    base_url, token = get_config_for_api()

    try:
        with open(file, 'r') as f:
            reader = csv.DictReader(f)
            rows = builtins.list(reader)

        # Build name -> id lookups
        with get_api_client(base_url, token) as client:
            categories = unwrap_envelope(tracko_sdk.CategoriesApi(client).get_all5()) or []
            accounts = unwrap_envelope(tracko_sdk.AccountsApi(client).get_all6()) or []
        cat_map = {c.name.lower(): c.id for c in categories if c.name}
        acc_map = {a.name.lower(): a.id for a in accounts if a.name}

        with Progress(
            TextColumn("[progress.description]{task.description}"),
            BarColumn(),
            TextColumn("[progress.percentage]{task.percentage:>3.0f}%"),
            TimeRemainingColumn(),
            console=console
        ) as progress:
            task = progress.add_task(f"Importing {len(rows)} transactions...", total=len(rows))

            with get_api_client(base_url, token) as client:
                api = tracko_sdk.TransactionsApi(client)

                for row in rows:
                    cat_name = (row.get('category') or '').strip().lower()
                    category_id = cat_map.get(cat_name)
                    if not category_id:
                        print_error(f"Unknown category '{row.get('category')}' for row: {row.get('name')}")
                        raise typer.Exit(1)

                    acc_name = (row.get('account') or '').strip().lower()
                    aid = acc_map.get(acc_name)
                    if not aid:
                        print_error(f"Unknown account '{row.get('account')}' for row: {row.get('name')}")
                        raise typer.Exit(1)

                    req = TransactionRequest(
                        account_id=aid,
                        category_id=category_id,
                        original_amount=float(row.get('amount', 0)),
                        original_currency=(row.get('currency') or '').strip() or currency,
                        transaction_type=_parse_type(row.get('type', 'expense')),
                        name=row.get('name', ''),
                        comments=row.get('comments'),
                        date=datetime.strptime(row['date'], "%Y-%m-%d") if row.get('date') else datetime.now()
                    )
                    unwrap_envelope(api.create1(req))
                    progress.update(task, advance=1)

        print_success(f"Imported {len(rows)} transactions successfully")

    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)


_TYPE_LABELS = {1: "Expense", 2: "Income", 3: "Transfer"}


@app.command()
def search(
    query: str = typer.Argument(..., help="Search text (max 200 chars)"),
    start_date: Optional[str] = typer.Option(None, "--start-date", help="Start date (YYYY-MM-DD)"),
    end_date: Optional[str] = typer.Option(None, "--end-date", help="End date (YYYY-MM-DD)"),
    min_amount: Optional[float] = typer.Option(None, "--min-amount", help="Minimum amount"),
    max_amount: Optional[float] = typer.Option(None, "--max-amount", help="Maximum amount"),
    account_ids: Optional[str] = typer.Option(None, "--account-ids", help="Comma-separated account IDs"),
    category_id: Optional[int] = typer.Option(None, "--category-id", help="Category ID"),
    page: Optional[int] = typer.Option(None, "--page", help="Page number (0-based)"),
    size: Optional[int] = typer.Option(None, "--size", help="Page size (1-100)"),
    raw: bool = typer.Option(False, "--raw", help="Output raw JSON"),
):
    """Search transactions by text with optional filters."""
    base_url, token = get_config_for_api()

    try:
        start = datetime.strptime(start_date, "%Y-%m-%d") if start_date else None
        end = datetime.strptime(end_date, "%Y-%m-%d") if end_date else None
    except ValueError as e:
        print_error(f"Invalid date format: {e}. Use YYYY-MM-DD.")
        raise typer.Exit(1)

    try:
        with spinner("Searching transactions..."):
            with get_api_client(base_url, token) as client:
                result = unwrap_envelope(tracko_sdk.TransactionsApi(client).search_transactions(
                    query=query,
                    page=page,
                    size=size,
                    start_date=start,
                    end_date=end,
                    min_amount=min_amount,
                    max_amount=max_amount,
                    account_ids=account_ids,
                    category_id=category_id,
                    expand=True,
                ))

        if raw:
            print_json(result)
            return

        hits = result.results or []
        if not hits:
            console.print("No results found.")
            return

        table = create_table(title="Search Results")
        table.add_column("ID", justify="right", style="cyan")
        table.add_column("Date", style="yellow")
        table.add_column("Name", style="green")
        table.add_column("Amount", justify="right", style="magenta")
        table.add_column("Type", style="blue")
        table.add_column("Category", style="dim")
        table.add_column("Account", style="dim")

        for hit in hits:
            txn = hit.transaction
            amount = txn.original_amount or txn.amount or 0
            currency = txn.original_currency or ""
            table.add_row(
                str(txn.id or ""),
                str(txn.var_date)[:10] if txn.var_date else "",
                str(txn.name or ""),
                f"{currency} {float(amount):.2f}".strip(),
                _TYPE_LABELS.get(txn.transaction_type, str(txn.transaction_type or "")),
                txn.category.name if txn.category else "",
                txn.account.name if txn.account else "",
            )

        console.print(table)
        console.print(
            f"\n[dim]Page {result.page} of {result.total_pages} "
            f"· {result.total_results} results · {result.search_time_ms}ms[/dim]"
        )

    except ApiException as e:
        handle_api_error(e)
    except (ConnectionError, MaxRetryError, NewConnectionError, OSError):
        print_error("Could not connect to API. Is the server running?")
        sys.exit(1)


@app.command()
def csv_template():
    """Print the CSV template expected by import_csv."""
    header = "date,amount,type,category,account,currency,name,comments"
    example = "2026-01-01,100.50,expense,FOOD,Cash,INR,Lunch,Team lunch at cafe"
    console.print(header)
    console.print(example)
