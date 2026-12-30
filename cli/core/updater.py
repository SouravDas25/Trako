"""Self-update of the packaged binary from its releases on GitHub."""
import hashlib
import json
import os
import platform
import subprocess
import sys
import tempfile
import time
import urllib.request
from datetime import datetime, timedelta, timezone
from functools import lru_cache
from typing import Optional, Tuple

import psutil

from .config import config_lock, get_update_setting, set_update_setting
from .tls import ssl_context

GITHUB_API = "https://api.github.com/repos/SouravDas25/Trako/releases/latest"
REQUEST_TIMEOUT = 5
DOWNLOAD_TIMEOUT = 120
CHECK_INTERVAL = timedelta(hours=24)
# How long an update waits for other commands to end, and when it is tried again if they do not.
WAIT_FOR_OTHERS_SECONDS = 10
RETRY_INTERVAL = timedelta(hours=1)


class UpdateError(Exception):
    """An update that was not installed. The message can be shown to the user."""


class BinaryInUseError(UpdateError):
    """Other commands kept running, so the binary could not be replaced."""


def get_current_version() -> Optional[str]:
    """Return the current build version, or None if dev build."""
    from ._build_version import BUILD_VERSION
    return BUILD_VERSION


def is_packaged_binary() -> bool:
    """Whether this is the packaged binary, the only kind of installation that can update itself."""
    return bool(getattr(sys, "frozen", False))


def get_platform_asset_name() -> Optional[str]:
    system = sys.platform
    machine = platform.machine().lower()

    if system == 'win32':
        return 'trako-windows-x86_64.exe'
    elif system == 'darwin':
        if machine in ('arm64', 'aarch64'):
            return 'trako-macos-arm64'
        return 'trako-macos-x86_64'
    elif system == 'linux':
        if machine in ('x86_64', 'amd64'):
            return 'trako-linux-x86_64'
    return None


@lru_cache(maxsize=1)
def _fetch_latest_release() -> Optional[dict]:
    """Fetch the latest release metadata. Cached for the process lifetime so a
    single command (e.g. ``update apply``) doesn't hit the GitHub API twice."""
    request = urllib.request.Request(
        GITHUB_API,
        headers={"Accept": "application/vnd.github+json"},
    )
    try:
        with urllib.request.urlopen(request, timeout=REQUEST_TIMEOUT, context=ssl_context()) as resp:
            return json.loads(resp.read().decode())
    except Exception:
        return None


def get_latest_version() -> Optional[str]:
    data = _fetch_latest_release()
    if data:
        return data.get("tag_name")
    return None


def check_for_update() -> Tuple[bool, Optional[str]]:
    current = get_current_version()
    if not current:
        return False, None

    latest = get_latest_version()
    if not latest:
        return False, None

    if latest != current:
        return True, latest
    return False, None


def _find_asset() -> Optional[dict]:
    """The file of the latest release for this system. A new release does not have all of its files right away."""
    name = get_platform_asset_name()
    release = _fetch_latest_release() or {}
    return next((asset for asset in release.get("assets", []) if name and asset.get("name") == name), None)


# --- Installing ---------------------------------------------------------------


def install_latest() -> None:
    """Put the latest release in the place of the running binary, which stays as it is if anything goes wrong.

    Do as little as possible afterwards: a packaged binary reads modules that it has not used yet from its own file,
    and that is now a different one.
    """
    asset = _find_asset()
    if asset is None:
        raise UpdateError("The latest release has no file for this system (yet).")

    binary = os.path.realpath(sys.executable)
    folder = os.path.dirname(binary)
    try:
        # In the same folder, because a file cannot be moved to another disk in one step.
        fd, new_binary = tempfile.mkstemp(prefix=".trako-update-", suffix=".exe" if os.name == "nt" else "", dir=folder)
        os.close(fd)
    except OSError:
        raise UpdateError(f"There is no permission to write to {folder}.") from None

    try:
        _download(asset, new_binary)
        os.chmod(new_binary, 0o755)
        _check_that_it_starts(new_binary)
        _replace_when_unused(binary, new_binary)
    except OSError as e:
        raise UpdateError(f"The new version could not be saved: {e.strerror or e}.") from None
    finally:
        if os.path.exists(new_binary):
            os.remove(new_binary)


def _download(asset: dict, path: str) -> None:
    checksum = hashlib.sha256()
    deadline = time.monotonic() + DOWNLOAD_TIMEOUT
    try:
        with urllib.request.urlopen(asset["browser_download_url"], timeout=REQUEST_TIMEOUT * 4,
                                    context=ssl_context()) as response:
            with open(path, "wb") as file:
                while chunk := response.read(256 * 1024):
                    if time.monotonic() > deadline:
                        raise TimeoutError
                    checksum.update(chunk)
                    file.write(chunk)
    except Exception:
        raise UpdateError("The download failed.") from None
    if asset.get("digest") != f"sha256:{checksum.hexdigest()}":
        raise UpdateError("The download is damaged.")


def _check_that_it_starts(path: str) -> None:
    try:
        result = subprocess.run(
            # Not just --help, after which it would look for an update of its own.
            [path, "update", "--help"],
            # The new binary has to unpack itself instead of using the files of this one.
            env={**os.environ, "PYINSTALLER_RESET_ENVIRONMENT": "1"},
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=60,
        )
        starts = result.returncode == 0
    except (OSError, subprocess.SubprocessError):
        starts = False
    if not starts:
        raise UpdateError("The new version does not start on this computer.")


def _replace_when_unused(binary: str, new_binary: str) -> None:
    """Replace the binary at a moment when no other command runs.

    A packaged binary reads its code from its own file, from the first moment until it ends. With another file in
    that place it fails, maybe after it has saved something and before it could say so.
    """
    deadline = time.monotonic() + WAIT_FOR_OTHERS_SECONDS
    while True:
        if not _is_used_by_others(binary):
            try:
                _replace(binary, new_binary)
                return
            except PermissionError:
                if os.name != "nt":
                    raise
                # Another command has just started.
        if time.monotonic() > deadline:
            raise BinaryInUseError("Other trako commands are still running. Try again when they are done.")
        time.sleep(0.1)


def _is_used_by_others(binary: str) -> bool:
    # A packaged binary runs as two processes, and the first one is the parent of this one.
    checked = {os.getpid(), *(process.pid for process in psutil.Process().parents())}
    # Once more for those that started in the meantime, so that the answer still holds when the binary is replaced.
    while new := set(psutil.pids()) - checked:
        if any(_runs(pid, binary) for pid in new):
            return True
        checked |= new
    return False


def _runs(pid: int, binary: str) -> bool:
    try:
        process = psutil.Process(pid)
        # The path itself can differ: Windows knows C:\Users\Administrator as C:\Users\ADMINI~1 too.
        if not os.path.samefile(process.exe(), binary):
            return False
        # A command that has ended stays in the list as a zombie until its parent notices. In containers that can take
        # forever.
        return process.status() != psutil.STATUS_ZOMBIE
    except (psutil.Error, OSError):
        return False  # it has ended, or belongs to the system


def _replace(binary: str, new_binary: str) -> None:
    if os.name != "nt":
        os.replace(new_binary, binary)
        return
    # Windows does not let go of the file of a running program, but it can be renamed.
    old_binary = binary + ".old"
    os.replace(binary, old_binary)
    try:
        os.replace(new_binary, binary)
    except OSError:
        os.replace(old_binary, binary)
        raise


def _remove_old_binary() -> None:
    """Remove what _replace left behind on Windows, where a program cannot delete itself."""
    try:
        os.remove(os.path.realpath(sys.executable) + ".old")
    except OSError:
        pass  # there is none, or another command still runs it


# --- Automatic updates --------------------------------------------------------


def keep_up_to_date() -> None:
    """Install a new release, or tell about it, at most once a day. Never gets in the way of the command that ran.

    Called after the command, so that its result does not have to wait. Writes to stderr, because scripts read stdout.
    """
    try:
        if not (is_packaged_binary() and get_current_version()) or not _claim_check():
            return
        _remove_old_binary()
        is_available, latest = check_for_update()
        # Without a file for this system there is nothing to install or to tell about, maybe tomorrow.
        if not is_available or _find_asset() is None:
            return
        if not get_update_setting("auto_update", True):
            _notify(f"Trako {latest} is available. Run 'trako update apply' to install it.")
            return
        try:
            install_latest()
            _notify(f"Trako was updated to {latest}. The next command uses it.")
        except BinaryInUseError:
            try_again_at = datetime.now(timezone.utc) + RETRY_INTERVAL
            set_update_setting("last_update_check", (try_again_at - CHECK_INTERVAL).isoformat())
        except UpdateError as e:
            _notify(f"Trako {latest} is available, but was not installed. {e}\n"
                    "Run 'trako update apply' to try again, or 'trako update disable' to stop these messages.")
    except (Exception, KeyboardInterrupt):
        pass


def _claim_check() -> bool:
    """Whether it is time to look for an update. Of several commands at the same time, only one gets True."""
    if not get_update_setting("auto_update_check", True):
        return False
    with config_lock():
        now = datetime.now(timezone.utc)
        try:
            if now - datetime.fromisoformat(get_update_setting("last_update_check")) < CHECK_INTERVAL:
                return False
        except (TypeError, ValueError):
            pass  # never looked before
        set_update_setting("last_update_check", now.isoformat())
        return True


def _notify(message: str) -> None:
    sys.stderr.write(f"\n{message}\n")
