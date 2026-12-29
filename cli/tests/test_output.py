"""Tests for output helpers."""
import os
import subprocess
import sys
from pathlib import Path

import pytest
from io import StringIO
from unittest.mock import patch

from cli.core.output import (
    print_success,
    print_error,
    print_warning,
    print_info,
    create_table
)


def test_print_success():
    """Test success message printing."""
    with patch('cli.core.output.console.print') as mock_print:
        print_success("Operation completed")
        mock_print.assert_called_once()
        args = mock_print.call_args[0][0]
        assert ("✓" in args or "[OK]" in args)
        assert "Operation completed" in args


def test_print_error():
    """Test error message printing."""
    with patch('cli.core.output.console.print') as mock_print:
        print_error("Something went wrong")
        mock_print.assert_called_once()
        args = mock_print.call_args[0][0]
        assert ("✗" in args or "[ERROR]" in args)
        assert "Something went wrong" in args


def test_print_warning():
    """Test warning message printing."""
    with patch('cli.core.output.console.print') as mock_print:
        print_warning("Be careful")
        mock_print.assert_called_once()
        args = mock_print.call_args[0][0]
        assert ("⚠" in args or "[WARN]" in args)
        assert "Be careful" in args


def test_print_info():
    """Test info message printing."""
    with patch('cli.core.output.console.print') as mock_print:
        print_info("FYI")
        mock_print.assert_called_once()
        args = mock_print.call_args[0][0]
        assert ("ℹ" in args or "[INFO]" in args)
        assert "FYI" in args


def test_create_table():
    """Test table creation."""
    table = create_table(title="Test Table")
    assert table.title == "Test Table"
    assert table.show_header is True


def test_create_table_with_columns():
    """Test table with columns and rows."""
    table = create_table(title="Users")
    table.add_column("ID", justify="right")
    table.add_column("Name")
    table.add_row("1", "John Doe")
    
    assert len(table.columns) == 2
    assert len(table.rows) == 1


@pytest.mark.parametrize("encoding", ["cp1252", "ascii"])
def test_output_in_an_old_encoding(encoding, tmp_path):
    """Windows redirects output in cp1252, and a container without a language setting may use ASCII."""
    result = subprocess.run(
        [sys.executable, "-m", "cli", "config", "list"],
        cwd=Path(__file__).resolve().parents[2],
        env={**os.environ, "HOME": str(tmp_path), "USERPROFILE": str(tmp_path), "PYTHONIOENCODING": encoding,
             "TRACKO_PROFILE": "default"},
        stdin=subprocess.DEVNULL, capture_output=True, timeout=60,
    )
    assert result.returncode == 0, result.stderr.decode("utf-8", "replace")
    assert "Configuration Profiles" in " ".join(result.stdout.decode("utf-8").split())
