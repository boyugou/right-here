"""Check the two sandbox boundaries and their shared group at source and after signing."""

import plistlib
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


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
    return plistlib.loads(subprocess.check_output(["codesign", "-d", "--entitlements", "-", "--xml", bundle], stderr=subprocess.DEVNULL))


def verify_readable(bundle):
    # Apple checks the permissions of installed payloads (90255), even when codesign
    # succeeds for the account that produced them. Include incremental build products.
    for path in (bundle, *bundle.rglob("*")):
        mode = path.stat().st_mode
        required = 0o005 if path.is_dir() or mode & 0o100 else 0o004
        if mode & required != required:
            raise ValueError(f"Not readable by all users after installation: {path.relative_to(bundle)}")


def check():
    host = plistlib.loads(Path("Apps/RightHere/RightHereAppStore.entitlements").read_bytes())
    extension = plistlib.loads(Path("Apps/FinderExtension/FinderExtensionAppStore.entitlements").read_bytes())
    verify(host, extension, source=True)
    # codesign defaults to a human-readable dump on current macOS. Exercise the real
    # reader on a disposable copy without ever running it or signing an installed file.
    if sys.platform == "darwin":
        with tempfile.TemporaryDirectory() as folder:
            bundle = Path(folder) / "sample.app"
            bundle.mkdir(mode=0o755)
            bundle.chmod(0o755)
            sample = bundle / "signature-fixture"
            shutil.copyfile("/usr/bin/true", sample)
            sample.chmod(0o700)
            try:
                verify_readable(bundle)
            except ValueError:
                pass
            else:
                raise SystemExit("Accepted an owner-only installer payload")
            sample.chmod(0o755)
            verify_readable(bundle)
            entitlements = Path(folder) / "sample.plist"
            entitlements.write_bytes(plistlib.dumps({BOOKMARKS: True}))
            subprocess.run(["codesign", "--force", "--sign", "-", "--entitlements", entitlements, sample], check=True, stderr=subprocess.PIPE)
            if signed(sample) != {BOOKMARKS: True}:
                raise ValueError("Cannot read the signed entitlements")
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
        verify_readable(Path(app))
        verify(signed(app), signed(plugin))
    print("ok: store sandbox, folder permissions and shared app group")
