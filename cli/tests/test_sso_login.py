"""Login through an external auth server, from the command line to the backend.

Each test runs the real CLI in processes of their own, with a home folder of its own.
run_cli_test.py starts the backend and frontend/e2e_auth_server.py, which stands in
for the auth server and notes everything that a correct client would not send.
"""
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from urllib.parse import urlencode

import pytest
import requests

PROJECT_ROOT = Path(__file__).resolve().parents[2]
BACKEND = "http://localhost:8080"
AUTH_SERVER = "http://localhost:9400"
REDIRECT_URI = "http://127.0.0.1:43823/oauth2redirect"
AUTH_SERVER_DEFAULTS = {
    "subject": "e2e-user",
    "token_failure": None,
    "refresh_delay": 0,
    "access_token_seconds": 300,
}
# The CLI renews an access token before it expires, so this one is renewed by every command.
SHORT_LIVED = 5


def control(**settings):
    requests.post(f"{AUTH_SERVER}/control", json=settings, timeout=5).raise_for_status()


def auth_server_status() -> dict:
    return requests.get(f"{AUTH_SERVER}/control", timeout=5).json()


class Trako:
    """The CLI on a computer without a display."""

    def __init__(self, home: Path):
        self.config_file = home / ".tracko-cli.json"
        self.config_file.write_text(json.dumps({"profiles": {"default": {"base_url": BACKEND}}}), encoding="utf-8")
        self.env = {
            **os.environ,
            "HOME": str(home),
            "USERPROFILE": str(home),
            "PYTHONIOENCODING": "utf-8",
            "TRACKO_PROFILE": "default",
        }
        for name in ("BROWSER", "DISPLAY", "WAYLAND_DISPLAY"):
            self.env.pop(name, None)

    def start(self, *args: str, **env: str) -> subprocess.Popen:
        return subprocess.Popen(
            [sys.executable, "-m", "cli", *args],
            cwd=PROJECT_ROOT,
            env={**self.env, **env},
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            encoding="utf-8",
        )

    def finish(self, process: subprocess.Popen) -> tuple[int, str]:
        output, progress = process.communicate(timeout=60)
        print(progress, output)
        return process.returncode, output

    def __call__(self, *args: str, **env: str) -> tuple[int, str]:
        return self.finish(self.start(*args, **env))

    def ok(self, *args: str, **env: str) -> str:
        code, output = self(*args, **env)
        assert code == 0, output
        return output

    def fails(self, *args: str, **env: str) -> str:
        code, output = self(*args, **env)
        assert code == 1, output
        # Rich breaks long lines
        return " ".join(output.split())

    def login_link(self) -> str:
        output = self.ok("auth", "login", "--sso", "--no-browser")
        return re.search(rf"^{AUTH_SERVER}\S+$", output, re.MULTILINE).group()

    def log_in(self):
        self.ok("auth", "finish-login", approve(self.login_link()))

    def email(self) -> str:
        return json.loads(self.ok("user", "me", "--raw"))["email"]


def approve(link: str) -> str:
    """Log in on another device, and return the address that its browser ends up at."""
    response = requests.get(link, allow_redirects=False, timeout=5)
    assert response.status_code == 302, response.text
    return response.headers["Location"]


@pytest.fixture
def trako(tmp_path):
    control(**AUTH_SERVER_DEFAULTS, revoke_sessions=True)
    known_violations = len(auth_server_status()["violations"])
    yield Trako(tmp_path)
    control(**AUTH_SERVER_DEFAULTS)
    assert auth_server_status()["violations"][known_violations:] == []


# --- Logging in --------------------------------------------------------------


def test_login_from_a_computer_without_a_browser(trako):
    link = trako.login_link()
    assert trako.fails("user", "me")  # not logged in yet

    trako.ok("auth", "finish-login", approve(link))

    assert trako.email() == "user@example.com"


@pytest.mark.skipif(sys.platform != "linux", reason="Only Linux runs without a display")
def test_login_notices_by_itself_that_there_is_no_browser(trako):
    output = trako.ok("auth", "login", "--sso")
    assert "finish-login" in output


def test_login_with_a_browser_on_this_computer(trako, tmp_path):
    browser = tmp_path / "browser.py"
    browser.write_text("import sys, urllib.request\nurllib.request.urlopen(sys.argv[1]).read()\n")
    command = f"{Path(sys.executable).as_posix()} {browser.as_posix()} %s"

    trako.ok("auth", "login", "--sso", BROWSER=command)

    assert trako.email() == "user@example.com"


def test_first_login_of_someone_without_a_trako_password(trako):
    control(subject="new-user")
    trako.log_in()
    assert trako.email() == "new-user@example.com"


def test_login_that_trako_refuses(trako):
    control(subject="unverified-user")

    output = trako.fails("auth", "finish-login", approve(trako.login_link()))

    assert "email address" in output
    assert "Not logged in" in trako.fails("user", "me")
    assert auth_server_status()["open_sessions"] == 0


def test_login_that_the_user_declines(trako):
    link = trako.login_link()
    state = re.search(r"[?&]state=([^&]+)", link).group(1)
    address = f"{REDIRECT_URI}?{urlencode({'error': 'access_denied', 'state': state})}"

    assert "declined" in trako.fails("auth", "finish-login", address)


def test_address_of_another_login_is_refused(trako):
    other = approve(trako.login_link())
    link = trako.login_link()

    assert "another login" in trako.fails("auth", "finish-login", other)

    # The right one still works
    trako.ok("auth", "finish-login", approve(link))


def test_finish_login_without_a_login(trako):
    assert "auth login --sso" in trako.fails("auth", "finish-login", f"{REDIRECT_URI}?code=a&state=b")


# --- Staying logged in -------------------------------------------------------


def test_login_lasts_longer_than_the_access_token(trako):
    control(access_token_seconds=SHORT_LIVED)
    trako.log_in()
    before = auth_server_status()["refresh_requests"]

    assert trako.email() == "user@example.com"
    assert trako.email() == "user@example.com"

    assert auth_server_status()["refresh_requests"] == before + 2


def test_access_token_is_used_until_it_expires(trako):
    trako.log_in()
    before = auth_server_status()["refresh_requests"]
    trako.email()
    assert auth_server_status()["refresh_requests"] == before


def test_commands_at_the_same_time_keep_the_login(trako):
    """The auth server ends a login when two commands send the same refresh token."""
    control(access_token_seconds=SHORT_LIVED, refresh_delay=0.3)
    trako.log_in()

    commands = [trako.start("user", "me", "--raw") for _ in range(6)]
    results = [trako.finish(command) for command in commands]

    assert [code for code, _ in results] == [0] * 6
    assert trako.email() == "user@example.com"


def test_login_survives_an_auth_server_that_is_down(trako):
    control(access_token_seconds=SHORT_LIVED)
    trako.log_in()

    control(token_failure={"status": 503, "error": "temporarily_unavailable"})
    assert "sign-in server" in trako.fails("user", "me")

    control(token_failure=None)
    assert trako.email() == "user@example.com"


def test_login_that_was_ended_on_the_auth_server(trako):
    control(access_token_seconds=SHORT_LIVED)
    trako.log_in()
    control(revoke_sessions=True)

    assert "trako auth login --sso" in trako.fails("user", "me")


# --- Logging out and keeping secrets -----------------------------------------


def test_logout_ends_the_login_on_the_auth_server(trako):
    trako.log_in()
    assert auth_server_status()["open_sessions"] == 1

    trako.ok("auth", "logout")

    assert auth_server_status()["open_sessions"] == 0
    assert "Not logged in" in trako.fails("user", "me")


def test_logout_while_the_auth_server_is_down(trako):
    control(access_token_seconds=SHORT_LIVED)
    trako.log_in()
    control(token_failure={"status": 503, "error": "temporarily_unavailable"})

    output = trako.ok("auth", "logout")

    assert "auth server" in output
    assert "Not logged in" in trako.fails("user", "me")


def test_password_login_replaces_the_sso_login(trako):
    control(access_token_seconds=SHORT_LIVED)
    trako.log_in()
    before = auth_server_status()["refresh_requests"]

    trako.ok("auth", "login", "--username", "user@example.com", "--password", "password")

    assert trako.email() == "user@example.com"
    assert auth_server_status()["refresh_requests"] == before


def test_secrets_are_not_shown(trako):
    trako.log_in()
    trako.login_link()  # leaves a login that is not finished
    stored = json.loads(trako.config_file.read_text(encoding="utf-8"))["profiles"]["default"]

    output = "".join(trako.ok("config", "show").split())

    assert stored["sso"]["refresh_token"][:12] not in output
    assert stored["sso_pending"]["code_verifier"][:12] not in output


@pytest.mark.skipif(os.name == "nt", reason="Windows has no file modes")
def test_only_the_user_can_read_the_config_file(trako):
    trako.log_in()
    assert trako.config_file.stat().st_mode & 0o077 == 0
