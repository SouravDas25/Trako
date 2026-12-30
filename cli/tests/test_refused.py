"""What happens to the login when the server refuses a command. Runs the CLI with a config file of its own."""
import json
import os
import subprocess
import sys
from pathlib import Path

import pytest

CONFIG_NAME = ".tracko-cli.json"


class Cli:
    def __init__(self, home: Path):
        self.home = home
        self.config_file = home / CONFIG_NAME
        self.config_file.write_text((Path.home() / CONFIG_NAME).read_text(encoding="utf-8"), encoding="utf-8")

    def run(self, *args) -> subprocess.CompletedProcess:
        return subprocess.run(
            [sys.executable, "-m", "cli", *args], capture_output=True, text=True, encoding="utf-8",
            cwd=Path(__file__).parents[2],
            env={**os.environ, "HOME": str(self.home), "USERPROFILE": str(self.home), "TRACKO_PROFILE": "test",
                 "PYTHONIOENCODING": "utf-8"},
        )

    @property
    def token(self) -> str | None:
        return json.loads(self.config_file.read_text(encoding="utf-8"))["profiles"]["test"].get("token")


@pytest.fixture
def cli(tmp_path):
    return Cli(tmp_path)


def test_refused_command_keeps_the_login(cli):
    """The server answers 401 for a transaction that is not the user's, which says nothing about the login."""
    token = cli.token
    assert token
    result = cli.run("split", "create", "--transaction-id", "999999", "--user-id", "me", "--amount", "1")
    assert result.returncode == 1
    assert "Not allowed" in result.stdout
    assert cli.token == token
    assert cli.run("user", "me").returncode == 0


def test_invalid_token_is_removed(cli):
    """A token that the server does not accept any more is of no use."""
    config = json.loads(cli.config_file.read_text(encoding="utf-8"))
    config["profiles"]["test"]["token"] = "invalid"
    cli.config_file.write_text(json.dumps(config), encoding="utf-8")
    result = cli.run("account", "list")
    assert result.returncode == 1
    assert "trako auth login" in result.stdout
    assert not cli.token
