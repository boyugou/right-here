"""Keep implementation files reviewable and limit growth in the remaining large test suites."""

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
EXISTING_TEST_SUITES = {
    "Tests/RightHereCoreTests/ConfigParserTests.swift": (1287, "config syntax and diagnostics"),
    "Tests/RightHereKitTests/ConfigSyncTests.swift": (1359, "sync and trust cases"),
    "Tests/RightHereKitTests/GitGuardTests.swift": (1156, "Git boundary cases"),
    "Tests/RightHereMCPTests/MCPServerTests.swift": (1330, "MCP transport and tool cases"),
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
        limit, reason = EXISTING_TEST_SUITES.get(relative, (LIMITS[Path(relative).parts[0]], ""))
        size = len(path.read_text(encoding="utf-8").splitlines())
        checked += 1
        if size > limit:
            suffix = f" (existing limit for {reason})" if reason else ""
            errors.append(f"{relative} has {size} lines, max {limit}{suffix}")
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    print(f"ok: {checked} source, script and test files are within their size limits")
    return 0


if __name__ == "__main__":
    sys.exit(main())
