import json
import os
import sys
import time
from contextlib import contextmanager
from typing import Callable, Dict, Any, Tuple, Optional, TypeVar

DEFAULT_BASE_URL = "https://trako.silent-samurai.org"

ENV_VAR_PROFILE = "TRACKO_PROFILE"
DEFAULT_PROFILE_NAME = "default"

# Longer than one command can hold the lock, which it does while it renews a login.
LOCK_TIMEOUT_SECONDS = 60

T = TypeVar("T")

_lock_depth = 0


def config_path() -> str:
    """Return the absolute path to the config file."""
    return os.path.join(os.path.expanduser("~"), ".tracko-cli.json")


@contextmanager
def config_lock():
    """Keep other commands from changing the config file.

    Hold it from reading the file until the change is saved. Otherwise a command that runs at the same time can bring
    back an old refresh token, and the auth server ends the login when that one is used again.
    The system releases the lock when the process ends, however that happens.
    """
    global _lock_depth
    if _lock_depth:
        _lock_depth += 1
        try:
            yield
        finally:
            _lock_depth -= 1
        return

    try:
        lock_file = open(config_path() + ".lock", "a+b")
    except OSError:
        yield  # Nothing can be saved here either, and save_config reports that.
        return

    with lock_file:
        _acquire(lock_file)
        _lock_depth = 1
        try:
            yield
        finally:
            _lock_depth = 0
            _release(lock_file)


if os.name == "nt":
    import msvcrt

    def _try_lock(lock_file) -> None:
        lock_file.seek(0)
        msvcrt.locking(lock_file.fileno(), msvcrt.LK_NBLCK, 1)

    def _release(lock_file) -> None:
        lock_file.seek(0)
        msvcrt.locking(lock_file.fileno(), msvcrt.LK_UNLCK, 1)
else:
    import fcntl

    def _try_lock(lock_file) -> None:
        fcntl.flock(lock_file, fcntl.LOCK_EX | fcntl.LOCK_NB)

    def _release(lock_file) -> None:
        fcntl.flock(lock_file, fcntl.LOCK_UN)


def _acquire(lock_file) -> None:
    deadline = time.monotonic() + LOCK_TIMEOUT_SECONDS
    while True:
        try:
            return _try_lock(lock_file)
        except OSError:
            if time.monotonic() > deadline:
                raise
            time.sleep(0.05)


def _retry_while_in_use(action: Callable[[], T]) -> T:
    """Windows refuses to replace a file that another command is reading, and to open one that is being replaced."""
    for _ in range(100):
        try:
            return action()
        except PermissionError:
            if os.name != "nt":
                raise
            time.sleep(0.02)
    return action()


def load_raw_config() -> Dict[str, Any]:
    """Load the raw JSON config from disk without migration logic."""
    path = config_path()
    if not os.path.exists(path):
        return {}
    try:
        with _retry_while_in_use(lambda: open(path, "r", encoding="utf-8")) as f:
            return json.load(f) or {}
    except Exception:
        return {}


def _migrate_config(cfg: Dict[str, Any]) -> Dict[str, Any]:
    """
    Migrate old flat config to profile-based config structure in memory.
    Old format: {"base_url": "...", "token": "..."}
    New format: {
        "active_profile": "default",
        "profiles": {
            "default": {"base_url": "...", "token": "..."}
        }
    }
    """
    # If it already has profiles, assume it's new format or mixed
    if "profiles" in cfg:
        # Ensure active_profile is set
        if "active_profile" not in cfg:
            cfg["active_profile"] = DEFAULT_PROFILE_NAME
        return cfg

    # If it has old keys at root, migrate them to default profile
    old_base_url = cfg.get("base_url")
    old_token = cfg.get("token")

    # Start fresh with new structure
    new_cfg = {
        "active_profile": DEFAULT_PROFILE_NAME,
        "profiles": {
            DEFAULT_PROFILE_NAME: {
                "base_url": old_base_url or DEFAULT_BASE_URL,
                "token": old_token
            }
        }
    }
    return new_cfg


def load_config() -> Dict[str, Any]:
    """Load config and ensure it is in the new format."""
    raw = load_raw_config()
    return _migrate_config(raw)


def save_config(cfg: Dict[str, Any]) -> None:
    """Save the config dictionary to disk. Only its owner can read it, because it contains tokens."""
    path = config_path()
    tmp = path + ".tmp"
    try:
        with open(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w", encoding="utf-8") as f:
            os.chmod(tmp, 0o600)
            json.dump(cfg, f, indent=2, sort_keys=True)
        _retry_while_in_use(lambda: os.replace(tmp, path))
    except Exception as e:
        print(f"Error saving config: {e}", file=sys.stderr)
        if os.path.exists(tmp):
            os.remove(tmp)


def get_active_profile_name() -> str:
    """
    Determine the active profile name.
    Priority:
    1. Environment variable TRACKO_PROFILE
    2. Config file 'active_profile'
    3. Default 'default'
    """
    env_profile = os.environ.get(ENV_VAR_PROFILE)
    if env_profile:
        return env_profile
    
    cfg = load_config()
    return cfg.get("active_profile", DEFAULT_PROFILE_NAME)


def get_profile_config(profile_name: str) -> Dict[str, Any]:
    """Get the configuration dict for a specific profile."""
    cfg = load_config()
    profiles = cfg.get("profiles", {})
    return profiles.get(profile_name, {})


def get_active_profile_config() -> Dict[str, Any]:
    """Get the configuration dict for the currently active profile."""
    return get_profile_config(get_active_profile_name())


def get_token_from_args_or_config(args) -> Tuple[Optional[str], str]:
    """
    Helper to resolve token and base_url.
    Priority:
    1. CLI args (--token, --base-url)
    2. Active Profile config
    3. Defaults
    """
    # 1. Args
    arg_base_url = getattr(args, "base_url", None)
    arg_token = getattr(args, "token", None)
    
    # If both provided via args, we don't need to look at config
    if arg_base_url and arg_token:
        return arg_token, arg_base_url

    # 2. Config (Active Profile)
    profile_cfg = get_active_profile_config()
    
    # Resolve
    base_url = arg_base_url or profile_cfg.get("base_url") or DEFAULT_BASE_URL
    token = arg_token or profile_cfg.get("token")
    
    return token, base_url


def update_profile(profile_name: str, updates: Dict[str, Any]) -> None:
    """Update keys in a specific profile and save. None removes a key."""
    with config_lock():
        cfg = load_config()
        if "profiles" not in cfg:
            cfg["profiles"] = {}

        if profile_name not in cfg["profiles"]:
            cfg["profiles"][profile_name] = {}
            # If creating a new profile, set default base_url if not provided
            if "base_url" not in updates:
                cfg["profiles"][profile_name]["base_url"] = DEFAULT_BASE_URL

        profile = {**cfg["profiles"][profile_name], **updates}
        cfg["profiles"][profile_name] = {k: v for k, v in profile.items() if v is not None}
        save_config(cfg)


def set_active_profile(profile_name: str) -> None:
    """Set the active profile in the config file."""
    with config_lock():
        cfg = load_config()
        # Ensure structure
        if "profiles" not in cfg:
            cfg["profiles"] = {}

        # Create profile if it doesn't exist
        if profile_name not in cfg["profiles"]:
            cfg["profiles"][profile_name] = {
                "base_url": DEFAULT_BASE_URL,
                "token": None
            }

        cfg["active_profile"] = profile_name
        save_config(cfg)


def list_profiles() -> Dict[str, Any]:
    """Return dict of profiles and the active one."""
    cfg = load_config()
    return {
        "active": get_active_profile_name(),
        "profiles": list(cfg.get("profiles", {}).keys())
    }


def get_update_setting(key: str, default: Any = None) -> Any:
    """Get an update-related setting from the config root."""
    return load_config().get(key, default)


def set_update_setting(key: str, value: Any) -> None:
    """Set an update-related setting in the config root and save."""
    with config_lock():
        cfg = load_config()
        cfg[key] = value
        save_config(cfg)
