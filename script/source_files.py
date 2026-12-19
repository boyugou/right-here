"""Handwritten files in the checkout, including work that has not been staged."""

from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parent.parent
GENERATED = {
    "Sources/RightHereCore/Documentation.generated.swift",
    "Sources/RightHereCore/Localization/LocalizationKey.generated.swift",
    "Sources/RightHereCore/Localization/Localizations.generated.swift",
    "Sources/RightHereCore/Localization/LocalizedMessage.generated.swift",
}


def source_files(*patterns: str) -> list[str]:
    paths = subprocess.check_output([
        "git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", *patterns,
    ], cwd=ROOT).decode().split("\0")
    files = []
    for relative in sorted(set(paths) - GENERATED):
        path = ROOT / relative
        if path.suffix in {".swift", ".py", ".sh"} and not path.is_symlink() and path.is_file():
            files.append(relative)
    return files
