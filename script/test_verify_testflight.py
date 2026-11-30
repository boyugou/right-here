"""Exercise distribution checks with fixtures. No network, signing key or tester accounts needed."""

import unittest

from verify_testflight import Pending, verify


class DistributionTests(unittest.TestCase):
    def setUp(self):
        self.group = {"id": "group", "attributes": {"isInternalGroup": True, "hasAccessToAllBuilds": True}}
        self.build = {"id": "build", "attributes": {"processingState": "VALID", "expired": False}}
        self.detail = {"attributes": {"internalBuildState": "IN_BETA_TESTING"}}
        self.pages = {
            "/v1/apps": {"data": [{"id": "app"}]},
            "/v1/apps/app/betaGroups": {"data": [self.group]},
            "/v1/builds": {"data": [self.build]},
            "/v1/builds/build/buildBetaDetail": {"data": self.detail},
            "/v1/betaGroups/group/relationships/builds": {"data": [{"id": "older"}], "links": {"next": "next-builds"}},
            "next-builds": {"data": [{"id": "build"}]},
            "/v1/betaGroups/group/betaTesters": {"data": [], "links": {"next": "next-testers"}},
            "next-testers": {"data": [{"attributes": {"email": "Fixture"}}]},
        }
        self.queries = {}

    def get(self, path, params=None):
        self.queries[path] = params
        return self.pages[path]

    def check(self):
        verify(self.get, "store-bundle", "1.0", "2", "group", {"fixture"})

    def test_verifies_the_exact_macos_build_group_and_testers_across_pages(self):
        self.check()
        self.assertEqual(self.queries["/v1/apps"], {"filter[bundleId]": "store-bundle"})
        self.assertEqual(self.queries["/v1/builds"], {
            "filter[app]": "app", "filter[preReleaseVersion.platform]": "MAC_OS",
            "filter[preReleaseVersion.version]": "1.0", "filter[version]": "2",
        })
        self.assertIsNone(self.queries["next-testers"])

    def test_waits_for_listing_processing_and_actual_group_assignment(self):
        self.pages["/v1/builds"]["data"] = []
        with self.assertRaises(Pending):
            self.check()
        self.pages["/v1/builds"]["data"] = [self.build]
        self.build["attributes"]["processingState"] = "PROCESSING"
        with self.assertRaises(Pending):
            self.check()
        self.build["attributes"]["processingState"] = "VALID"
        self.detail["attributes"]["internalBuildState"] = "PROCESSING"
        with self.assertRaises(Pending):
            self.check()
        self.detail["attributes"]["internalBuildState"] = "IN_BETA_TESTING"
        self.pages["next-builds"]["data"] = []
        with self.assertRaises(Pending):
            self.check()

    def test_stops_for_wrong_group_settings_expiration_and_missing_members(self):
        for key in ["isInternalGroup", "hasAccessToAllBuilds"]:
            self.group["attributes"][key] = False
            with self.subTest(key=key), self.assertRaises(ValueError):
                self.check()
            self.group["attributes"][key] = True
        self.build["attributes"]["expired"] = True
        with self.assertRaisesRegex(ValueError, "expired"):
            self.check()
        self.build["attributes"]["expired"] = False
        self.pages["next-testers"]["data"] = []
        with self.assertRaisesRegex(ValueError, "1 of 1"):
            self.check()


if __name__ == "__main__":
    unittest.main()
