"""Tests for user commands with real backend integration."""
import pytest

from cli.main import app


def test_user_me(runner):
    """Shows the user who is logged in."""
    result = runner.invoke(app, ["user", "me"])
    assert result.exit_code == 0
    assert "user@example.com" in result.stdout


@pytest.mark.parametrize("command", ["list", "get", "upsert"])
def test_no_commands_for_other_users(runner, command):
    """The CLI is for one user, and does not manage others."""
    result = runner.invoke(app, ["user", command, "--help"])
    assert result.exit_code == 2
    assert "No such command" in result.output
