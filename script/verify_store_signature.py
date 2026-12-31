"""Check the two sandbox boundaries and their shared group at source and after signing."""

import plistlib
from pathlib import Path
import subprocess
import sys


APP = "com.boyugou.righthere.store"
GROUPS = "com.apple.security.application-groups"
TEAM = "com.apple.developer.team-identifier"
BOOKMARKS = "com.apple.security.files.bookmarks.app-scope"
PANEL = "com.apple.security.files.user-selected.read-write"


def verify(host, extension, *, source=False):
    prefix = "$(TeamIdentifierPrefix)" if source else (host.get(TEAM) or "") + "."
    if prefix == ".":
        raise ValueError("Missing signing team")
    for identifier, values in [(APP, host), (APP + ".FinderExtension", extension)]:
        expected = {
            "com.apple.security.app-sandbox": True,
            BOOKMARKS: True,
            GROUPS: [prefix + APP],
        }
        if identifier == APP:
            expected[PANEL] = True
        if not source:
            expected[TEAM] = host[TEAM]
            expected["com.apple.application-identifier"] = prefix + identifier
        if values != expected:
            wrong = sorted(k for k in set(values) | set(expected) if values.get(k) != expected.get(k))
            raise ValueError(f"Unexpected entitlements for {identifier}: {', '.join(wrong)}")


def signed(bundle):
    return plistlib.loads(subprocess.check_output(["codesign", "-d", "--entitlements", "-", bundle], stderr=subprocess.DEVNULL))


def check():
    host = plistlib.loads(Path("Apps/RightHere/RightHereAppStore.entitlements").read_bytes())
    extension = plistlib.loads(Path("Apps/FinderExtension/FinderExtensionAppStore.entitlements").read_bytes())
    verify(host, extension, source=True)
    for identifier, values in [(APP, host), (APP + ".FinderExtension", extension)]:
        values.update({TEAM: "TEST", GROUPS: ["TEST." + APP], "com.apple.application-identifier": "TEST." + identifier})
    verify(host, extension)
    for change in [{TEAM: "OTHER"}, {GROUPS: []}, {BOOKMARKS: False}, {PANEL: True}, {"com.apple.security.network.client": True}]:
        try:
            verify(host, extension | change)
        except ValueError:
            continue
        raise SystemExit("Invalid extension signature passed the check")


if __name__ == "__main__":
    if sys.argv[1:] == ["--check"]:
        check()
    else:
        app, plugin = sys.argv[1:]
        verify(signed(app), signed(plugin))
    print("ok: store sandbox, folder permissions and shared app group")
