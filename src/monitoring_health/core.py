"""Reusable monitoring helpers for log analysis and health checks."""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Iterable

DEFAULT_FAILURE_PATTERNS = (
    "error",
    "failed",
    "refused",
    "lost",
    "timeout",
    "exception",
    "fatal",
    "crash",
)
DEFAULT_WARNING_PATTERNS = (
    "warn",
    "slow",
    "retry",
    "deprecated",
    "high memory",
    "disk space",
    "rate limit",
)
DEFAULT_CRITICAL_PATTERNS = (
    "outofmemory",
    "oom",
    "segfault",
    "panic",
    "fatal error",
    "connection refused",
)


@dataclass(slots=True)
class LogSummary:
    """Counts extracted from a log stream."""

    total_lines: int = 0
    errors: list[str] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)
    critical: list[str] = field(default_factory=list)

    @property
    def error_count(self) -> int:
        return len(self.errors)

    @property
    def warning_count(self) -> int:
        return len(self.warnings)

    @property
    def critical_count(self) -> int:
        return len(self.critical)


def classify_log_line(
    line: str,
    *,
    failure_patterns: Iterable[str] = DEFAULT_FAILURE_PATTERNS,
    warning_patterns: Iterable[str] = DEFAULT_WARNING_PATTERNS,
    critical_patterns: Iterable[str] = DEFAULT_CRITICAL_PATTERNS,
) -> str:
    """Classify a log line as critical, error, warning, or info."""

    lowered = line.lower()
    if any(pattern in lowered for pattern in critical_patterns):
        return "critical"
    if any(pattern in lowered for pattern in failure_patterns):
        return "error"
    if any(pattern in lowered for pattern in warning_patterns):
        return "warning"
    return "info"


def summarize_log_lines(lines: Iterable[str]) -> LogSummary:
    """Summarize a stream of log lines into actionable counters."""

    summary = LogSummary()
    for line in lines:
        summary.total_lines += 1
        bucket = classify_log_line(line)
        if bucket == "critical":
            summary.critical.append(line)
        elif bucket == "error":
            summary.errors.append(line)
        elif bucket == "warning":
            summary.warnings.append(line)
    return summary
