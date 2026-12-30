"""Every kind of thing can be read, and deleted again. With real backend integration."""
import json
import uuid

import pytest

from cli.main import app


def _run(runner, *args, **kwargs):
    result = runner.invoke(app, [str(a) for a in args], **kwargs)
    assert result.exit_code == 0
    return result.stdout


@pytest.mark.parametrize("group, options", [
    ("account", ["--currency", "INR"]),
    ("category", ["--type", "EXPENSE"]),
    ("contact", ["--phone", "12345"]),
])
def test_get_and_delete(runner, group, options):
    name = f"{group}{uuid.uuid4().hex}"
    created = json.loads(_run(runner, group, "add", "--name", name, *options, "--raw"))
    assert json.loads(_run(runner, group, "get", created["id"]))["name"] == name

    assert "deleted" in _run(runner, group, "delete", created["id"], input="y\n")

    assert runner.invoke(app, [group, "get", str(created["id"])]).exit_code == 1


def test_get_and_delete_split(runner, created_expense):
    created = json.loads(_run(runner, "split", "create", "--transaction-id", created_expense, "--user-id", "me",
                              "--amount", 10, "--raw"))
    assert json.loads(_run(runner, "split", "get", created["id"]))["amount"] == 10

    assert "deleted" in _run(runner, "split", "delete", created["id"], input="y\n")

    assert json.loads(_run(runner, "split", "for-transaction", created_expense)) == []


def test_delete_currency(runner):
    _run(runner, "currency", "add", "--code", "CHF", "--rate", 90)
    assert "CHF" in _run(runner, "currency", "list")
    _run(runner, "currency", "delete", "CHF", input="y\n")
    assert "CHF" not in _run(runner, "currency", "list")


def test_delete_store_entry(runner):
    name = f"entry{uuid.uuid4().hex}"
    _run(runner, "store", "create", "--name", name, "--value", "1")
    _run(runner, "store", "delete", name, input="y\n")
    assert name not in _run(runner, "store", "list", "--raw")
