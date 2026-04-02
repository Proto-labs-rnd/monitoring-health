"""Smoke tests for monitoring-health project."""

import subprocess
from pathlib import Path

PROJECT = Path(__file__).resolve().parent.parent

# All .sh files in the project root
SH_SCRIPTS = sorted(PROJECT.glob("*.sh"))

# Key scripts that must exist
KEY_SCRIPTS = [
    "auto-monitor.sh",
    "hybrid-monitor.sh",
    "deploy-p2-cortex.sh",
]


def test_scripts_exist():
    """Key shell scripts are present in the project root."""
    for name in KEY_SCRIPTS:
        assert (PROJECT / name).is_file(), f"Missing key script: {name}"


def test_readme_exists():
    """README.md exists and is non-empty."""
    readme = PROJECT / "README.md"
    assert readme.is_file(), "README.md missing"
    assert readme.stat().st_size > 0, "README.md is empty"


def test_no_syntax_errors():
    """Every .sh script passes bash -n syntax check."""
    assert SH_SCRIPTS, "No .sh scripts found"
    for script in SH_SCRIPTS:
        result = subprocess.run(
            ["bash", "-n", str(script)],
            capture_output=True,
            text=True,
        )
        assert result.returncode == 0, (
            f"Syntax error in {script.name}:\n{result.stderr}"
        )
