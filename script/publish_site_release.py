#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# ///
"""Publish the release shown by the website after its DMG and Homebrew cask agree."""

import argparse
import json
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory


def output(*args: str, cwd: Path | None = None) -> str:
    return subprocess.check_output(args, cwd=cwd, text=True).strip()


def published_version(release: dict, cask: str) -> str:
    tag = release["tag_name"]
    if release["draft"] or release["prerelease"] or not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", tag):
        raise ValueError(f"{tag} is not a stable release")
    version = tag[1:]
    assets = {item["name"]: item for item in release["assets"] if item["state"] == "uploaded" and item["size"] > 0}
    named = f"Right-Here-{version}.dmg"
    digest = assets.get(named, {}).get("digest") or ""
    if not re.fullmatch(r"sha256:[0-9a-f]{64}", digest) or assets.get("Right-Here.dmg", {}).get("digest") != digest:
        raise ValueError(f"The versioned and permanent DMG for {tag} must both be uploaded with the same SHA-256")
    if named + ".sha256" not in assets:
        raise ValueError(f"The checksum file for {named} is missing")
    if not re.search(rf'^\s*version "{re.escape(version)}"$', cask, re.MULTILINE) or not re.search(
        rf'^\s*sha256 "{digest.removeprefix("sha256:")}"$', cask, re.MULTILINE
    ):
        raise ValueError(f"The published Homebrew cask does not yet match the DMG for {tag}")
    return version


def identity(root: Path) -> tuple[str, str]:
    """Who the website's commit is by: the author of the checked-out commit. git's own setting can be a private mailbox, and the commit is public."""
    name, email = output("git", "log", "-1", "--format=%an%n%ae", cwd=root).split("\n")
    if not email.endswith("@users.noreply.github.com"):
        raise ValueError("The author address of the checked-out commit is not GitHub's noreply one")
    return name, email


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dry-run", action="store_true", help="generate and check the pages in a temporary checkout")
    parser.add_argument("--expect", metavar="VERSION", help="require the public latest release to have this version")
    parser.add_argument("--tap", help="Homebrew repository (default: the repository owner's homebrew-tap)")
    options = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    name, email = identity(root)
    repo = output("gh", "repo", "view", "--json", "nameWithOwner", "--jq", ".nameWithOwner", cwd=root)
    tap = options.tap or repo.split("/")[0] + "/homebrew-tap"
    with TemporaryDirectory(prefix="right-here-site-") as temporary:
        site = Path(temporary) / "site"
        subprocess.run(["git", "clone", "--quiet", "--depth=1", "--single-branch", "--branch", "gh-pages",
                        output("git", "remote", "get-url", "origin", cwd=root), str(site)], check=True)
        release = json.loads(output("gh", "api", f"repos/{repo}/releases/latest", cwd=root))
        cask = output("gh", "api", "-H", "Accept: application/vnd.github.raw+json",
                      f"repos/{tap}/contents/Casks/right-here.rb", cwd=root)
        version = published_version(release, cask)
        if options.expect and version != options.expect:
            raise ValueError(f"Expected {options.expect}, but the latest public release is {version}")
        source = site / "tools/release-version.txt"
        if not source.is_file():
            raise ValueError("The website checkout has no tools/release-version.txt")
        source.write_text(version + "\n")
        for tool, args in [
            ("render_pages.py", []),
            ("set_base_url.py", ["https://boyugou.github.io/right-here/"]),
            ("check_i18n.py", []),
            ("check_site.py", []),
        ]:
            subprocess.run([sys.executable, str(site / "tools" / tool), *args], cwd=site, check=True)
        changes = output("git", "diff", "--name-only", cwd=site).splitlines()
        if not changes:
            print(f"The website already shows the published release {version}.")
            return
        expected = {"tools/release-version.txt", "index.html", "docs.html"}
        if unexpected := set(changes) - expected:
            raise ValueError(f"Rendering changed files outside the release update: {sorted(unexpected)}")
        print(f"Website release {version}: {', '.join(changes)}", flush=True)
        if options.dry_run:
            return
        subprocess.run(["git", "add", "--", *changes], cwd=site, check=True)
        subprocess.run(["git", "-c", f"user.name={name}", "-c", f"user.email={email}",
                        "commit", "-qm", f"Show the published Right Here {version} download"], cwd=site, check=True)
        subprocess.run(["git", "push", "origin", "HEAD:gh-pages"], cwd=site, check=True)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
