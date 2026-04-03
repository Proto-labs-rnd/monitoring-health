# Contributing

## Development loop

1. Edit scripts or Python package code
2. Run the tests
3. Run shell syntax checks
4. Update the changelog when behavior changes

## Useful commands

```bash
python3 -m pip install -e .[test]
python3 -m pytest -q
bash -n *.sh
```

## Rules

- Keep scripts loopback/local-first
- Do not commit secrets or host-specific paths unless they are documentation-only examples
- Prefer small, testable helpers in `src/monitoring_health/` for shared logic
