"""Tests for split commands and the split schema with real backend integration."""
import json
import re
from pathlib import Path

import pytest
import requests

from cli.main import app
from tracko_sdk.models.split import Split

from .conftest import _extract_id_from_output


@pytest.fixture
def contact(runner):
    """Create a contact via CLI and return its ID."""
    result = runner.invoke(app, ["contact", "add", "--name", "Asha", "--phone", "9000000001"])
    assert result.exit_code == 0
    return _extract_id_from_output(result.output)


@pytest.fixture
def user_id(runner):
    result = runner.invoke(app, ["user", "me", "--raw"])
    assert result.exit_code == 0
    return json.loads(result.stdout)["id"]


@pytest.fixture
def create_split(runner, created_expense, contact, user_id):
    """Split the expense of 42 with the contact, and return what the command says."""
    def create(*options):
        return runner.invoke(app, [
            "split", "create",
            "--transaction-id", str(created_expense),
            "--user-id", user_id,
            "--contact-id", str(contact),
            *options,
        ])
    return create


def _splits_of(runner, transaction_id):
    result = runner.invoke(app, ["split", "list", "--raw"])
    if "No splits found" in result.stdout:
        return []
    assert result.exit_code == 0
    return [split for split in json.loads(result.stdout) if split["transactionId"] == transaction_id]


def _row_of(runner, transaction_id):
    """The cells of the only split of the transaction in the table of all splits."""
    result = runner.invoke(app, ["split", "list"])
    assert result.exit_code == 0
    rows = [[cell.strip() for cell in re.split("[│┃|]", line)[1:-1]] for line in result.stdout.splitlines()]
    return next(row for row in rows if len(row) > 1 and row[1] == str(transaction_id))


def test_split_create_by_weight(runner, created_expense, create_split):
    """The amount is the contact's part of the expense."""
    result = create_split("--weight", "1.5", "--total-weight", "6")
    assert result.exit_code == 0

    [split] = _splits_of(runner, created_expense)
    assert split["amount"] == 10.5
    assert split["weight"] == 1.5
    assert split["totalWeight"] == 6
    assert "1.5 of 6" in _row_of(runner, created_expense)


def test_split_create_by_weight_keeps_a_given_amount(runner, created_expense, create_split):
    """Somebody can have rounded the amount already."""
    result = create_split("--weight", "1", "--total-weight", "3", "--amount", "14.01")
    assert result.exit_code == 0

    [split] = _splits_of(runner, created_expense)
    assert (split["amount"], split["weight"], split["totalWeight"]) == (14.01, 1, 3)


def test_split_create_by_amount_has_no_weight(runner, created_expense, create_split):
    result = create_split("--amount", "20")
    assert result.exit_code == 0

    [split] = _splits_of(runner, created_expense)
    assert (split["amount"], split["weight"], split["totalWeight"]) == (20, None, None)
    assert "20.00" in _row_of(runner, created_expense)


@pytest.mark.parametrize("options", [
    [],
    ["--weight", "1"],
    ["--total-weight", "3"],
    ["--weight", "1", "--total-weight", "0"],
    ["--weight", "4", "--total-weight", "3"],
    ["--weight", "1", "--amount", "14"],
])
def test_split_create_refuses_incomplete_weights(runner, created_expense, create_split, options):
    """Neither an amount nor both weights, or weights that make no sense."""
    result = create_split(*options)
    assert result.exit_code == 1
    assert "weight" in result.output
    assert _splits_of(runner, created_expense) == []


@pytest.mark.parametrize("command", ["for-transaction", "for-contact", "unsettled", "unsettled-contact"])
def test_split_lists_are_json(runner, created_expense, contact, create_split, command):
    """--raw prints nothing but JSON, with an object for each split."""
    assert create_split("--weight", "1", "--total-weight", "4").exit_code == 0
    ids = {"for-transaction": [created_expense], "for-contact": [contact], "unsettled-contact": [contact]}
    result = runner.invoke(app, ["split", command, *map(str, ids.get(command, [])), "--raw"])
    assert result.exit_code == 0

    [split] = [s for s in json.loads(result.stdout) if s["transactionId"] == created_expense]
    assert (split["contactId"], split["amount"], split["weight"], split["totalWeight"]) == (contact, 10.5, 1, 4)


def test_split_schema_is_up_to_date(mock_config):
    """openapi.json and the SDK have the splits as the backend describes them."""
    base_url = mock_config["profiles"]["test"]["base_url"]
    live = requests.get(f"{base_url}/v3/api-docs", timeout=30).json()["components"]["schemas"]["Split"]

    openapi = json.loads((Path(__file__).parents[2] / "openapi.json").read_text(encoding="utf-8"))
    assert openapi["components"]["schemas"]["Split"] == live
    assert {field.alias or name for name, field in Split.model_fields.items()} == set(live["properties"])
