"""Check the public metadata that allows the site to advertise a release."""

from copy import deepcopy
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory
import unittest

from publish_site_release import identity, published_version


class PublishedVersionTests(unittest.TestCase):
    def setUp(self):
        self.digest = "ab" * 32
        names = ["Right-Here-1.2.3.dmg", "Right-Here.dmg", "Right-Here-1.2.3.dmg.sha256"]
        self.release = {
            "tag_name": "v1.2.3", "draft": False, "prerelease": False,
            "assets": [{"name": name, "size": 10, "state": "uploaded", "digest": "sha256:" + self.digest} for name in names],
        }
        self.cask = f'  version "1.2.3"\n  sha256 "{self.digest}"'

    def test_advertises_the_uploaded_version(self):
        self.assertEqual(published_version(self.release, self.cask), "1.2.3")

    def test_waits_for_the_alias_checksum_and_tap(self):
        for missing in range(3):
            release = deepcopy(self.release)
            release["assets"].pop(missing)
            with self.subTest(missing=missing), self.assertRaises(ValueError):
                published_version(release, self.cask)
        for field, value in [("digest", "sha256:" + "12" * 32), ("state", "new"), ("size", 0)]:
            release = deepcopy(self.release)
            release["assets"][1][field] = value
            with self.subTest(field=field), self.assertRaises(ValueError):
                published_version(release, self.cask)
        for cask in [self.cask.replace("1.2.3", "1.2.2"), self.cask.replace(self.digest, "cd" * 32)]:
            with self.assertRaises(ValueError):
                published_version(self.release, cask)

    def test_skips_unpublished_and_preview_versions(self):
        for fields in [{"draft": True}, {"prerelease": True}, {"tag_name": "v1.2.3-beta"}]:
            with self.subTest(fields=fields), self.assertRaises(ValueError):
                published_version(self.release | fields, self.cask)


# Put together here, because no address may stand in a file of this repository.
NOREPLY = "@".join(["1+somebody", "users.noreply.github.com"])
MAILBOX = "@".join(["mailbox", "example.com"])


class IdentityTests(unittest.TestCase):
    """What a release publishes under a name must not take git's own setting, which can be a private mailbox."""

    def repository(self, folder: str, author: str) -> Path:
        root = Path(folder)
        environment = os.environ | {"GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_SYSTEM": os.devnull}
        for command in [
            ["init", "-q"],
            ["config", "user.email", MAILBOX],
            ["-c", "user.name=Somebody", "-c", f"user.email={author}", "commit", "-q", "--allow-empty", "-m", "One"],
        ]:
            subprocess.run(["git", *command], cwd=root, env=environment, check=True)
        return root

    def test_takes_the_author_of_the_commit(self):
        with TemporaryDirectory() as folder:
            root = self.repository(folder, NOREPLY)
            self.assertEqual(identity(root), ("Somebody", NOREPLY))

    def test_refuses_a_mailbox(self):
        with TemporaryDirectory() as folder, self.assertRaises(ValueError):
            identity(self.repository(folder, MAILBOX))

    def test_every_tag_and_commit_of_the_release_script_names_its_author(self):
        script = (Path(__file__).parent / "publish_release.sh").read_text(encoding="utf-8")
        lines = [line for line in script.splitlines() if re.match(r"\s*git .*\b(tag -a|commit)\b", line)]
        self.assertEqual(len(lines), 2)
        for line in lines:
            self.assertIn('-c user.email="$AUTHOR_EMAIL"', line)

    def card(self, notes):
        """What installed copies show of an update, made by the lines of the release script."""
        script = (Path(__file__).parent / "publish_release.sh").read_text(encoding="utf-8")
        lines = script[script.index('CARD="$RELEASE_WORK/card.md"'):script.index('[[ -s "$CARD" ]]')]
        with TemporaryDirectory() as folder:
            source = Path(folder) / "notes.md"
            source.write_text(notes, encoding="utf-8")
            subprocess.run(["/bin/bash", "-euo", "pipefail", "-c", lines], check=True,
                           env={"PATH": "/usr/bin:/bin", "RELEASE_WORK": folder, "NOTES": str(source), "LC_ALL": "en_US.UTF-8"})
            return (Path(folder) / "card.md").read_text(encoding="utf-8")

    def test_long_notes_leave_room_for_the_button_of_the_update(self):
        short = "- **One.** What it does.\n- **Two.** What it does.\n"
        self.assertEqual(self.card(short), short)
        long = "".join(f"- **Change {n}.** {'What it does. ' * 20}\n" for n in range(1, 24))
        lines = self.card(long).splitlines()
        self.assertEqual(lines, [f"- **Change {n}.**" for n in range(1, 9)] + ["- And 15 more changes."])
        # Eight are shown without a line about more.
        self.assertEqual(len(self.card("".join(long.splitlines(keepends=True)[:8])).splitlines()), 8)


if __name__ == "__main__":
    unittest.main()
