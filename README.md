# Monitoring Health

Monitoring and health-check tooling for the Proto homelab.

## What’s included

- **Ollama health monitoring** with local/remote fallback logic
- **Log analysis** for Docker and service logs without LLMs
- **Model observatory** scripts for cataloging and exporting model metadata
- **Deployment and safety checks** for Ollama, Trivy, and restic

## Install

```bash
cd projects/monitoring-health
python3 -m pip install -e .[test]
```

## Quickstart

Show the package CLI help:

```bash
monitoring-health --help
```

Summarize a log file:

```bash
monitoring-health /var/log/docker.log --errors-only
```

Run the Python health monitor directly:

```bash
python3 ollama-health-monitor.py --duration 5 --interval 15
```

## Key scripts

- `ollama-health-monitor.py` — polls local Ollama, falls back to remote, and notifies on state changes
- `log-analyzer.sh` — grep/awk-based log triage
- `models-observatory-v2.sh` — registry of local/cloud/hybrid models
- `ollama-install.sh` — install and bootstrap Ollama
- `security-check-trivy.sh` — container security scan helper
- `restic-backup-check.sh` — backup verification helper

## Configuration

`ollama-health-monitor.py` accepts:

- `--local-url`
- `--remote-url`
- `--timeout`
- `--interval`
- `--duration`

The scripts are intentionally self-contained and do not require secrets in the repo.

## Architecture

- Shell scripts handle operational workflows and system bootstrap.
- The `monitoring_health` Python package provides reusable log-analysis primitives and a clean CLI.
- Tests cover the shared Python core and the main user-facing flows.

## Testing

```bash
python3 -m pytest -q
bash -n *.sh
```

## License

MIT
