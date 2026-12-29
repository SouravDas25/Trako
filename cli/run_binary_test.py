#!/usr/bin/env python3
"""Build the packaged CLI, and let it update itself while other commands run.

Builds two versions of the binary, with a local server in the place of GitHub and of Trako. The first
version then runs commands in bursts, as agents do, and has to replace itself with the second one
without breaking any of them.

Requires: the Python package ``pyinstaller`` and what the CLI needs.
"""
import collections
import hashlib
import json
import os
import random
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(PROJECT_ROOT))
from cli.core.updater import get_platform_asset_name  # noqa: E402

BINARY_NAME = "trako.exe" if os.name == "nt" else "trako"
BURSTS = 5
COMMANDS_PER_BURST = 6


class Server:
    """GitHub with one release, v2, and a Trako that is healthy."""

    def __init__(self):
        self.binary = b""
        server = self

        class Handler(BaseHTTPRequestHandler):
            def do_GET(self):
                if self.path == "/download":
                    body = server.binary
                elif self.path == "/latest":
                    body = json.dumps({"tag_name": "v2", "assets": [{
                        "name": get_platform_asset_name(),
                        "browser_download_url": f"{server.url}/download",
                        "digest": "sha256:" + hashlib.sha256(server.binary).hexdigest(),
                    }]}).encode()
                else:
                    body = b'{"status": "UP"}'
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *args):
                pass

        http_server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.url = f"http://127.0.0.1:{http_server.server_port}"
        threading.Thread(target=http_server.serve_forever, daemon=True).start()


def build(version: str, folder: Path, github_url: str) -> Path:
    """Build the binary as a release does, but with another version and another GitHub."""
    shutil.copytree(PROJECT_ROOT / "cli", folder / "cli", ignore=shutil.ignore_patterns("__pycache__", "tests"))
    shutil.copy(PROJECT_ROOT / "trako.spec", folder)
    (folder / "cli/core/_build_version.py").write_text(f"BUILD_VERSION = {version!r}\n")
    updater = folder / "cli/core/updater.py"
    lines = updater.read_text(encoding="utf-8").splitlines()
    lines = [f'GITHUB_API = "{github_url}/latest"' if line.startswith("GITHUB_API = ") else line for line in lines]
    updater.write_text("\n".join(lines) + "\n", encoding="utf-8")

    result = subprocess.run(
        [sys.executable, "-m", "PyInstaller", "trako.spec", "--noconfirm"],
        cwd=folder,
        env={**os.environ, "PYTHONPATH": os.pathsep.join([str(folder), str(PROJECT_ROOT / "sdk")]),
             "PYINSTALLER_CONFIG_DIR": str(folder / "cache")},
        capture_output=True, text=True, encoding="utf-8", errors="replace",
    )
    if result.returncode != 0:
        print(result.stderr[-3000:])
        raise SystemExit(f"Could not build {version}")
    return folder / "dist" / BINARY_NAME


class Computer:
    """A home folder and a folder with the binary."""

    def __init__(self, folder: Path, server_url: str):
        self.binary = folder / "bin" / BINARY_NAME
        self.binary.parent.mkdir(parents=True)
        self.config_file = folder / ".tracko-cli.json"
        self.config = {"profiles": {"default": {"base_url": server_url}}}
        # Like a small container, which has no language setting and no display
        self.env = {name: value for name, value in os.environ.items()
                    if name not in ("LANG", "LC_ALL", "LC_CTYPE", "PYTHONIOENCODING", "PYTHONUTF8", "DISPLAY")}
        self.env.update(HOME=str(folder), USERPROFILE=str(folder), TRACKO_PROFILE="default")

    def install(self, binary: Path):
        """Install a binary that has never looked for an update."""
        shutil.copy(binary, self.binary)
        self.config_file.write_text(json.dumps(self.config))

    def run(self, *args: str) -> tuple[int, str, str]:
        result = subprocess.run([self.binary, *args], env=self.env, stdin=subprocess.DEVNULL, capture_output=True,
                                timeout=120, text=True, encoding="utf-8", errors="replace")
        return result.returncode, result.stdout, result.stderr


def check_one_update(computer: Computer, v1: Path, v2: Path) -> bool:
    computer.install(v1)
    code, output, messages = computer.run("config", "list")
    print(f"One command: exit {code}, {messages.strip()!r}")
    ok = code == 0 and "✓" in output and "updated to v2" in messages and computer.binary.read_bytes() == v2.read_bytes()

    code, output, _ = computer.run("update")
    print(f"The next one: exit {code}, {output.strip()!r}")
    return ok and code == 0 and "latest version (v2)" in output


def check_bursts(computer: Computer, v1: Path, v2: Path) -> bool:
    random.seed(1)
    results = collections.Counter()
    updated = 0

    def command(_):
        time.sleep(random.uniform(0, 5))
        code, output, messages = computer.run("health", "check")
        results["ok" if code == 0 else f"exit {code}: {(output + messages)[-300:]}"] += 1

    for _ in range(BURSTS):
        computer.install(v1)
        with ThreadPoolExecutor(COMMANDS_PER_BURST) as pool:
            list(pool.map(command, range(COMMANDS_PER_BURST)))
        updated += computer.binary.read_bytes() == v2.read_bytes()

    print(f"{BURSTS} bursts, {updated} of them updated the binary. Commands: {dict(results)}")
    return updated == BURSTS and results["ok"] == BURSTS * COMMANDS_PER_BURST


def main() -> int:
    server = Server()
    with tempfile.TemporaryDirectory(prefix="trako-binary-test-", ignore_cleanup_errors=True) as folder:
        folder = Path(folder)
        print("Building two versions of the binary...")
        with ThreadPoolExecutor() as pool:
            v1, v2 = pool.map(lambda version: build(version, folder / version, server.url), ["v1", "v2"])
        server.binary = v2.read_bytes()

        computer = Computer(folder / "computer", server.url)
        ok = check_one_update(computer, v1, v2) and check_bursts(computer, v1, v2)
    print("OK" if ok else "FAILED")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
