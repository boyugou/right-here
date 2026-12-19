#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# ///
"""Check handwritten Swift or apply the repository's formatting rules explicitly."""

import argparse
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

from source_files import ROOT, source_files

CACHE = ROOT / ".build" / "swift-tools"
# Upstream macOS archive and executable digests. Verify cached executables on every run.
TOOLS = {
    "swiftformat": (
        "nicklockwood/SwiftFormat/releases/download/0.64.8/swiftformat.zip",
        "0e72c4bbd35c795723fcb1d9baf672eecac1a9569fed1bd8afc2f79f0c0ce67b",
        "60805c693ac5252963c22f6b29ba12cdf357b5bcaffe408643c504ad6f093459",
    ),
    "swiftlint": (
        "realm/SwiftLint/releases/download/0.65.1/portable_swiftlint.zip",
        "c1e429b0599cf1b516f369a2d9ec04eaf0e436f3c12b637df8851fa52ff694d0",
        "52112ece2dfa99c2442a1367f9a365d43784714cf224c3675bf8bc2f18ebd7c8",
    ),
}


def digest(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def tool(name: str) -> Path:
    release, archive_hash, binary_hash = TOOLS[name]
    target = CACHE / name
    if target.is_file() and not target.is_symlink() and digest(target) == binary_hash and os.access(target, os.X_OK):
        return target
    CACHE.mkdir(parents=True, exist_ok=True)
    print(f"Fetching {release}", file=sys.stderr)
    with tempfile.TemporaryDirectory(dir=CACHE) as folder:
        archive = Path(folder) / "tool.zip"
        subprocess.run([
            "/usr/bin/curl", "-q", "-fsSL", "--proto", "=https", "--retry", "2", "--max-time", "90",
            "-o", archive, "https://github.com/" + release,
        ], check=True)
        if digest(archive) != archive_hash:
            sys.exit(f"error: unexpected archive checksum for {name}")
        binary = Path(folder) / name
        with zipfile.ZipFile(archive) as package:
            binary.write_bytes(package.read(name))
        if digest(binary) != binary_hash:
            sys.exit(f"error: unexpected executable checksum for {name}")
        binary.chmod(0o755)
        binary.replace(target)
    return target


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--format", action="store_true", help="apply SwiftFormat before checking")
    args = parser.parse_args()
    os.chdir(ROOT)
    for config in (".swiftformat", ".swiftlint.yml", "Tests/.swiftlint.yml"):
        if not Path(config).is_file():
            sys.exit(f"error: missing {config}")
    files = ["./" + name for name in source_files("*.swift")]
    if not files:
        sys.exit("error: no Swift files found")
    formatter = [tool("swiftformat"), "--cache", "ignore"]
    linter = tool("swiftlint")
    if args.format:
        subprocess.run([*formatter, *files], check=True)
    formatted = subprocess.run([*formatter, "--lint", *files])
    linted = subprocess.run([linter, "lint", "--no-cache", "--strict", "--quiet", *files])
    if formatted.returncode:
        print("Check SwiftFormat diagnostics above. Apply formatting with ./script/swift_style.py --format", file=sys.stderr)
    if formatted.returncode or linted.returncode:
        return 1
    print(f"ok: SwiftFormat and SwiftLint checked {len(files)} Swift files")
    return 0


if __name__ == "__main__":
    sys.exit(main())
