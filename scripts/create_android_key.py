#!/usr/bin/env python3
"""Create the permanent key that signs the Android app. Run this once.

Android only installs an update that is signed with the same key as the installed
app. So keep a backup of the folder that this creates, and never publish it.

The key also goes into the GitHub secrets of the repository, where the release
workflow finds it. Needs openssl (Git for Windows has it) and a logged-in gh.
"""
import argparse
import base64
import os
import secrets
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = "SouravDas25/Trako"
KEY_SECRET = "ANDROID_KEYSTORE_BASE64"
PASSWORD_SECRET = "ANDROID_KEYSTORE_PASSWORD"
VALID_DAYS = 365 * 30


def find_openssl() -> str:
    candidates = [shutil.which("openssl")]
    git = shutil.which("git")
    if git:
        candidates += [str(p / "mingw64" / "bin" / "openssl.exe") for p in Path(git).parents]
    for candidate in candidates:
        if candidate and Path(candidate).is_file():
            return candidate
    sys.exit("openssl was not found. Install Git, which has it, and try again.")


def check_github():
    """Stop before anything is created if the key could not be stored, or exists."""
    if not shutil.which("gh"):
        sys.exit("The GitHub CLI (gh) was not found.")
    result = subprocess.run(["gh", "secret", "list", "--repo", REPO],
                            capture_output=True, text=True)
    if result.returncode != 0:
        sys.exit(f"Could not read the GitHub secrets: {result.stderr.strip()}")
    names = {line.split()[0] for line in result.stdout.splitlines() if line.strip()}
    if names & {KEY_SECRET, PASSWORD_SECRET}:
        sys.exit("GitHub already has a signing key. With a new one, installed apps "
                 "could no longer be updated, so nothing was changed.")


def create_key(folder: Path):
    openssl = find_openssl()
    password = secrets.token_hex(24)
    env = {**os.environ, "KEY_PASSWORD": password}
    folder.mkdir(parents=True, mode=0o700)
    with tempfile.TemporaryDirectory() as tmp:
        key, cert, config = (Path(tmp) / name for name in ("key.pem", "cert.pem", "config"))
        config.write_text("[req]\ndistinguished_name = name\nprompt = no\n[name]\nCN = Trako\n")
        subprocess.run([openssl, "req", "-x509", "-newkey", "rsa:4096", "-sha256",
                        "-nodes", "-days", str(VALID_DAYS), "-config", str(config),
                        "-keyout", str(key), "-out", str(cert)],
                       check=True, capture_output=True)
        subprocess.run([openssl, "pkcs12", "-export", "-name", "trako",
                        "-inkey", str(key), "-in", str(cert),
                        "-out", str(folder / "trako.p12"), "-passout", "env:KEY_PASSWORD"],
                       check=True, capture_output=True, env=env)
    (folder / "password.txt").write_text(password + "\n")


def upload(folder: Path):
    values = {
        KEY_SECRET: base64.b64encode((folder / "trako.p12").read_bytes()).decode(),
        PASSWORD_SECRET: (folder / "password.txt").read_text().strip(),
    }
    for name, value in values.items():
        subprocess.run(["gh", "secret", "set", name, "--repo", REPO],
                       input=value, text=True, check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--folder", type=Path, default=Path.home() / "trako-android-key")
    parser.add_argument("--no-upload", action="store_true",
                        help="only create the files, for a test")
    args = parser.parse_args()

    if args.folder.exists():
        sys.exit(f"{args.folder} already exists, so nothing was changed.")
    if not args.no_upload:
        check_github()
    create_key(args.folder)
    print(f"Created the key in {args.folder}")
    if not args.no_upload:
        upload(args.folder)
        print("Stored it in the GitHub secrets.")
        print("Now back up that folder somewhere safe, such as a password manager.")


if __name__ == "__main__":
    main()
