"""Filling an account with sample data, against the real backend."""
import json
import os
import subprocess
import sys
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parents[2]


def _run(*args: str, answer: str = "") -> str:
    """Run a Python program from the project folder with the profile of the tests, which has to succeed."""
    result = subprocess.run([sys.executable, *args], cwd=PROJECT_ROOT, input=answer, timeout=110,
                            capture_output=True, encoding="utf-8", env={**os.environ, "PYTHONIOENCODING": "utf-8"})
    print(result.stdout, result.stderr)
    assert result.returncode == 0
    return result.stdout


def _names(group: str) -> list[str]:
    return [item["name"] for item in json.loads(_run("-m", "cli", group, "list", "--raw"))]


def test_seed_adds_sample_data():
    output = _run("-m", "cli", "db", "seed", answer="y\n")
    assert "seeded successfully" in output
    assert "90 transactions" in output
    assert "HDFC Savings" in _names("account")
    assert "Salary" in _names("category")


def test_seed_can_run_again():
    """It uses what is there already, such as the categories that every new user gets."""
    _run("-m", "cli", "db", "seed", "--skip-transactions", answer="y\n")
    before = {group: sorted(_names(group)) for group in ("account", "category", "contact")}

    _run("-m", "cli", "db", "seed", "--skip-transactions", answer="y\n")

    assert {group: sorted(_names(group)) for group in before} == before


def test_seed_script():
    output = _run(str(PROJECT_ROOT / "cli" / "seed_database.py"))
    assert "SEEDING COMPLETE" in output
    assert "Failed" not in output
    assert "Splits created: 3" in output
