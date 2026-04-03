"""Behavioral tests for monitoring-health."""

from pathlib import Path

import pytest

from monitoring_health.core import classify_log_line, summarize_log_lines
from monitoring_health.cli import main

PROJECT = Path(__file__).resolve().parent.parent


def test_scripts_exist():
    for name in ["auto-monitor.sh", "hybrid-monitor.sh", "deploy-p2-cortex.sh"]:
        assert (PROJECT / name).is_file(), f"Missing key script: {name}"


def test_readme_exists_and_mentions_cli():
    readme = (PROJECT / "README.md").read_text(encoding="utf-8")
    assert "monitoring-health" in readme
    assert "Ollama" in readme


def test_classify_log_line_detects_severity():
    assert classify_log_line("fatal error: connection refused") == "critical"
    assert classify_log_line("retrying request after timeout") == "error"
    assert classify_log_line("disk space low warning") == "warning"


def test_summarize_log_lines_counts_categories():
    summary = summarize_log_lines([
        "ok",
        "fatal error: connection refused",
        "warning: high memory usage",
        "request failed",
    ])
    assert summary.total_lines == 4
    assert summary.critical_count == 1
    assert summary.error_count == 1
    assert summary.warning_count == 1


def test_cli_help_and_missing_file(tmp_path, capsys):
    assert main([]) == 0
    missing = tmp_path / "missing.log"
    with pytest.raises(SystemExit):
        main([str(missing)])
    out = capsys.readouterr().err
    assert "log file not found" in out
