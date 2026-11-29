"""Check the public metadata that allows the site to advertise a release."""

from copy import deepcopy
import unittest

from publish_site_release import published_version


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


if __name__ == "__main__":
    unittest.main()
