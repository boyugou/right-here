"""Check size limits for handwritten code and tests."""

from pathlib import Path
import sys

from source_files import ROOT, source_files

LIMITS = {
    "Apps": 800,
    "Sources": 800,
    "script": 800,
    "Tests": 1000,
}


def main() -> int:
    errors = []
    files = source_files(*LIMITS)
    for relative in files:
        path = ROOT / relative
        limit = LIMITS[Path(relative).parts[0]]
        size = len(path.read_text(encoding="utf-8").splitlines())
        if size > limit:
            errors.append(f"{relative} has {size} lines, max {limit}")
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    print(f"ok: {len(files)} source, script and test files are within their size limits")
    return 0


if __name__ == "__main__":
    sys.exit(main())
