"""The packaged binary keeps itself up to date.

Each test runs the real CLI in a process of its own. Only two things are not real: a file stands
in for the binary, and a local server for GitHub.
"""
import hashlib
import json
import os
import subprocess
import sys
import threading
from datetime import datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import pytest

from cli.core.updater import get_platform_asset_name

PROJECT_ROOT = Path(__file__).resolve().parents[2]
INSTALLED = b"the installed binary"
# Something that starts and ends well when it is asked for help
WORKING = Path(r"C:\Windows\System32\curl.exe").read_bytes() if os.name == "nt" else b"#!/bin/sh\nexit 0\n"
BROKEN = b"this does not start"

# A program that can run for some seconds in the place of the binary, and how to make it do so
LONG_RUNNING = Path(r"C:\Windows\System32\ping.exe" if os.name == "nt" else "/bin/bash")
FOR_THREE_SECONDS = ["-n", "4", "127.0.0.1"] if os.name == "nt" else ["-c", "read -t 3"]

# Makes the CLI believe that it is the packaged binary of version v1.
AS_BINARY = """
import os, sys
from cli.core import _build_version, updater
updater.WAIT_FOR_OTHERS_SECONDS = float(os.environ.get("TEST_WAIT", 10))
sys.frozen, sys.executable, updater.GITHUB_API = True, sys.argv[1], sys.argv[2]
_build_version.BUILD_VERSION = "v1"
sys.argv = ["trako", *sys.argv[3:]]
from cli.main import main
main()
"""


class GitHub:
    """Has one release, v2."""

    def __init__(self):
        self.requests = []
        self.status = 200
        self.download = WORKING
        self.digest = None
        self.asset_name = get_platform_asset_name()
        github = self

        class Handler(BaseHTTPRequestHandler):
            def do_GET(self):
                github.requests.append(self.path)
                body = github.download if self.path == "/download" else github.release()
                self.send_response(github.status)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *args):
                pass

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.url = f"http://127.0.0.1:{self.server.server_port}"
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def release(self) -> bytes:
        digest = self.digest or "sha256:" + hashlib.sha256(self.download).hexdigest()
        return json.dumps({"tag_name": "v2", "assets": [
            {"name": self.asset_name, "browser_download_url": f"{self.url}/download", "digest": digest},
        ]}).encode()


class Installation:
    def __init__(self, folder: Path, github: GitHub):
        self.github = github
        self.home = folder / "home"
        self.home.mkdir()
        self.folder = folder / "bin"
        self.folder.mkdir()
        self.binary = self.folder / "trako.exe"
        self.binary.write_bytes(INSTALLED)

    def start(self, *args: str, **env: str) -> subprocess.Popen:
        return subprocess.Popen(
            [sys.executable, "-c", AS_BINARY, str(self.binary), f"{self.github.url}/latest", *args],
            cwd=PROJECT_ROOT,
            env={**os.environ, "HOME": str(self.home), "USERPROFILE": str(self.home),
                 "PYTHONIOENCODING": "utf-8", "TRACKO_PROFILE": "default", **env},
            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, encoding="utf-8",
        )

    def finish(self, process: subprocess.Popen) -> tuple[int, str, str]:
        output, notices = process.communicate(timeout=60)
        print(output, notices)
        assert "Traceback" not in notices
        return process.returncode, output, " ".join(notices.split())

    def __call__(self, *args: str, **env: str) -> tuple[int, str, str]:
        return self.finish(self.start(*args, **env))

    def installed(self) -> str:
        return {INSTALLED: "v1", WORKING: "v2"}.get(self.binary.read_bytes(), "another")

    def last_check_was(self, hours_ago: float):
        """Let time pass since the last time the CLI looked for an update."""
        config_file = self.home / ".tracko-cli.json"
        config = json.loads(config_file.read_text(encoding="utf-8"))
        last_check = datetime.fromisoformat(config["last_update_check"]) - timedelta(hours=hours_ago)
        config["last_update_check"] = last_check.isoformat()
        config_file.write_text(json.dumps(config), encoding="utf-8")

    def is_unchanged(self) -> bool:
        """Still the old binary, and nothing was left next to it."""
        return self.installed() == "v1" and os.listdir(self.folder) == ["trako.exe"]


@pytest.fixture
def github():
    github = GitHub()
    yield github
    github.server.shutdown()
    github.server.server_close()


@pytest.fixture
def trako(tmp_path, github):
    return Installation(tmp_path, github)


# --- Automatic updates -------------------------------------------------------


def test_updates_itself(trako):
    code, output, notices = trako("config", "list")

    assert code == 0
    assert trako.installed() == "v2"
    assert "v2" in notices
    assert "v2" not in output  # scripts read this
    if os.name != "nt":
        assert os.access(trako.binary, os.X_OK)


def test_looks_for_updates_once_a_day(trako, github):
    trako("config", "list")
    seen = len(github.requests)
    trako("config", "list")
    assert len(github.requests) == seen
    trako.last_check_was(hours_ago=25)
    trako("config", "list")
    assert len(github.requests) > seen


def test_result_of_the_command_stays_the_same(trako):
    code, output, _ = trako("config", "show", "--profile", "unknown")
    assert code == 1
    assert "not found" in output
    assert trako.installed() == "v2"


def test_commands_at_the_same_time_update_once(trako, github):
    results = [trako.finish(command) for command in [trako.start("config", "list") for _ in range(5)]]

    assert [code for code, _, _ in results] == [0] * 5
    assert github.requests.count("/download") == 1
    assert trako.installed() == "v2"


# --- Other commands that are running -----------------------------------------
# They read code from the file of the binary all the time, and fail when it changes.


@pytest.fixture
def other_command(trako):
    """Another command, which takes about three seconds."""
    trako.binary.write_bytes(LONG_RUNNING.read_bytes())
    trako.binary.chmod(0o755)
    command = subprocess.Popen([trako.binary, *FOR_THREE_SECONDS], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL)
    yield command
    command.kill()
    command.wait()


def test_update_waits_for_other_commands(trako, other_command):
    code, _, notices = trako("config", "list")
    assert code == 0
    assert "v2" in notices
    assert other_command.poll() is not None
    assert trako.installed() == "v2"


def test_update_is_put_off_while_other_commands_run(trako, github, other_command):
    code, _, notices = trako("config", "list", TEST_WAIT="0.2")
    assert code == 0
    assert "pdate" not in notices
    assert trako.installed() == "another"

    # It does not download the update again with every command, but later on the same day.
    downloads = github.requests.count("/download")
    trako("config", "list", TEST_WAIT="0.2")
    assert github.requests.count("/download") == downloads
    trako.last_check_was(hours_ago=1.5)
    trako("config", "list")
    assert trako.installed() == "v2"


# --- Updates that go wrong ---------------------------------------------------


def test_damaged_download_is_not_installed(trako, github):
    github.digest = "sha256:" + "0" * 64
    code, _, notices = trako("config", "list")
    assert code == 0
    assert "damaged" in notices
    assert trako.is_unchanged()


def test_binary_that_does_not_start_is_not_installed(trako, github):
    github.download = BROKEN
    code, _, notices = trako("config", "list")
    assert code == 0
    assert "does not start" in notices
    assert trako.is_unchanged()


def test_github_that_is_down_is_not_mentioned(trako, github):
    github.status = 503
    code, _, notices = trako("config", "list")
    assert code == 0
    assert "pdate" not in notices
    assert trako.is_unchanged()


def test_release_without_a_file_for_this_system_yet(trako, github):
    github.asset_name = "trako-for-another-system"
    code, _, notices = trako("config", "list")
    assert code == 0
    assert "pdate" not in notices
    assert trako.is_unchanged()


@pytest.mark.skipif(os.name == "nt" or os.geteuid() == 0, reason="Nothing stops this user from writing there")
def test_folder_that_the_user_cannot_write_to(trako, github):
    trako.folder.chmod(0o555)
    code, _, notices = trako("config", "list")
    trako.folder.chmod(0o755)
    assert code == 0
    assert "permission" in notices and "trako update apply" in notices
    assert "/download" not in github.requests
    assert trako.is_unchanged()


# --- Settings and commands ---------------------------------------------------


def test_only_tell_about_updates(trako):
    trako("update", "enable", "--no-auto-update")
    _, _, notices = trako("config", "list")
    assert "v2" in notices and "trako update apply" in notices
    assert trako.is_unchanged()


def test_automatic_updates_can_be_turned_on_again(trako):
    trako("update", "enable", "--no-auto-update")
    trako("update", "enable")
    trako("config", "list")
    assert trako.installed() == "v2"


def test_updates_can_be_turned_off(trako, github):
    trako("update", "disable")
    trako("config", "list")
    assert github.requests == []
    assert trako.is_unchanged()


def test_shell_completion_does_not_update(trako, github):
    trako(_TRAKO_COMPLETE="complete_bash", COMP_WORDS="trako con", COMP_CWORD="1")
    assert github.requests == []


def test_update_by_hand(trako):
    code, output, _ = trako("update", "apply")
    assert code == 0
    assert "v2" in output
    assert trako.installed() == "v2"


def test_update_by_hand_that_goes_wrong(trako, github):
    github.download = BROKEN
    code, output, _ = trako("update", "apply")
    assert code == 1
    assert "does not start" in output
    assert trako.is_unchanged()
