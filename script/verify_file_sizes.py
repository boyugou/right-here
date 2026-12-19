"""Check size limits for handwritten code and tests."""

from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent
LIMITS = {
    "Apps": 800,
    "Sources": 800,
    "script": 800,
    "Tests": 1000,
}
GENERATED_SOURCES = {
    "Sources/RightHereCore/Localization/Localizations.generated.swift",
    "Sources/RightHereCore/Localization/LocalizedMessage.generated.swift",
}


def main() -> int:
    tracked = subprocess.check_output(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", *LIMITS],
        cwd=ROOT,
    ).decode().split("\0")
    errors = []
    checked = 0
    for relative in sorted(set(tracked)):
        path = ROOT / relative
        if path.suffix not in {".swift", ".py", ".sh"} or path.is_symlink() or not path.is_file():
            continue
        if relative in GENERATED_SOURCES:
            continue
        limit = LIMITS[Path(relative).parts[0]]
        size = len(path.read_text(encoding="utf-8").splitlines())
        checked += 1
        if size > limit:
            errors.append(f"{relative} has {size} lines, max {limit}")
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    print(f"ok: {checked} source, script and test files are within their size limits")
    return 0


if __name__ == "__main__":
    sys.exit(main())
