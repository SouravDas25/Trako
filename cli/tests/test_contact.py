"""Tests for contact commands with real backend integration."""
import json

import pytest

from cli.main import app


def _json(result) -> dict:
    assert result.exit_code == 0
    return json.loads(result.stdout)


@pytest.fixture
def created_contact(runner):
    """Create a contact with a phone number and an email, and return its ID."""
    return _json(runner.invoke(app, [
        "contact", "add", "--name", "FixtureContact",
        "--phone", "12345", "--email", "fixture@example.com", "--raw",
    ]))["id"]


def _update(runner, contact_id, *options) -> dict:
    """Update the contact and read it back from the server."""
    assert runner.invoke(app, ["contact", "update", str(contact_id), *options]).exit_code == 0
    return _json(runner.invoke(app, ["contact", "get", str(contact_id)]))


def test_contact_update_name_keeps_phone_and_email(runner, created_contact):
    contact = _update(runner, created_contact, "--name", "Renamed")
    assert contact["name"] == "Renamed"
    assert contact["phoneNo"] == "12345"
    assert contact["email"] == "fixture@example.com"


def test_contact_update_changes_and_removes_what_is_given(runner, created_contact):
    contact = _update(runner, created_contact, "--name", "FixtureContact", "--phone", "67890", "--email", "")
    assert contact["phoneNo"] == "67890"
    assert not contact["email"]
