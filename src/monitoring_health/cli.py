"""CLI for monitoring-health."""

from __future__ import annotations

import argparse
from pathlib import Path

from .core import summarize_log_lines


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="monitoring-health",
        description="Analyze Docker/Ollama logs and summarize health signals.",
    )
    parser.add_argument("logfile", nargs="?", help="Path to a log file to inspect")
    parser.add_argument("--errors-only", action="store_true", help="Print only errors and critical lines")
    parser.add_argument("--service", help="Filter by service name before analysis")
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)

    if not args.logfile:
        parser.print_help()
        return 0

    path = Path(args.logfile)
    if not path.exists():
        parser.error(f"log file not found: {path}")

    lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    if args.service:
        lines = [line for line in lines if args.service in line]

    summary = summarize_log_lines(lines)
    print(f"Total lines: {summary.total_lines}")
    print(f"Errors: {summary.error_count}")
    print(f"Warnings: {summary.warning_count}")
    print(f"Critical: {summary.critical_count}")

    if args.errors_only:
        for line in summary.critical + summary.errors:
            print(line)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
