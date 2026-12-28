# Releasing

New releases require Apple silicon and macOS 15.0 (Sequoia) or later.

## Steps

[WORKFLOW.md](WORKFLOW.md#when-a-version-is-released) says when there is a release. A regular version starts with `next` brought to `main`.

1. **Pass the gate.** `./script/verify_all.sh` must pass, and the working tree must be clean.
   - After a change to the MCP server, also run `./script/verify_mcp_protocol.py`. It checks the server's answers against the schemas of
     every protocol version that it claims. It needs `swift build` and, the first time, the network.
   - `./script/verify_macos_wording.py` checks our names for the System Settings panes and the Finder menu items against the macOS that it
     runs on. CI runs it on the Sequoia and Tahoe images.
2. **Raise the version** in all of these places:
   - `Sources/RightHereCore/AppIdentity.swift` (`AppIdentity.version`),
   - `MARKETING_VERSION` in `project.yml`,
   - the top heading of `CHANGELOG.md` (rename `## Unreleased` to `## <version> (<date>)`),
   - the two files in `packaging/homebrew`,
   - the `version` in `plugins/right-here/.claude-plugin/plugin.json`.

   `./script/verify_version.py` checks that they agree.
3. **Store the notarization credentials** once for each Mac. Skip this if a notarytool keychain profile of the same team is there:
   `xcrun notarytool history --keychain-profile <name>` shows whether it works.

   ```sh
   xcrun notarytool store-credentials <profile> --apple-id <id> --team-id <team> --password <app-specific-password>
   ```

4. **Push the commit** that raises the version, after the gate. Then publish from `main`:

   ```sh
   ./script/publish_release.sh --dry-run        # every check, and the release notes that it would publish
   NOTARY_PROFILE=<profile> SUPERSEDES=v<older> ./script/publish_release.sh     # titled "Right Here <version>"; RELEASE_TITLE changes it
   ```

5. **Commit the cask and the formula.** The script writes the new version and checksums into `packaging/homebrew` and pushes both files
   to the tap, [boyugou/homebrew-tap](https://github.com/boyugou/homebrew-tap), whose CI then installs them as a person would. Look at
   the change, commit it and push it. Change the "latest is" line of `ROADMAP.md` in the same commit. End its title with `[skip ci]`: no
   program changes, and the CI machines are shared.
6. **Bring `main` back to `next`** (`git merge`), so that the next version starts from this one.
7. **Update the screenshots.** They show the version in the sidebar of the window. Render them again ([`WEBSITE.md`](WEBSITE.md) lists the
   flags): the three of the website, each light and dark, and the one of the README. Resize them to 800 px. Push `gh-pages`. A patch that
   changes nothing in the window keeps the pictures of the version before it.
8. **Try the DMG on a new user account.** Open the app and press Set Up (with no config, the window asks first), or run `rh setup`. Then run
   `rh doctor --probe-launch`: a terminal window opens and closes, and macOS asks once whether Right Here may control it.

## What `publish_release.sh` checks and does

It refuses to run unless all of these are true:

- the tree is clean, HEAD is `main`, and HEAD equals `origin/main`;
- the versions agree, and the top numbered section of `CHANGELOG.md` is this version;
- neither the tag nor the release exists;
- `gh` is signed in;
- `xcrun notarytool history --keychain-profile <profile>` works. So a profile that is gone is found before the build;
- the active GitHub account has push access to this repository and the tap.

Before signing, a real release waits for the CI workflow on the exact source commit to pass on both Sequoia and Tahoe.
This catches optimizer failures in the supported Xcode version when a newer Xcode builds the app locally.
The script rechecks the checkout and remote main before building and tagging.

For desktop verification on Sequoia, use signed builds and check Finder extension activation, Copy Path, New File,
Open With, and the direct edition's Quick Actions, Shortcuts and terminal launch. Use macOS 15.0 when available.
See [Manual checks](MANUAL_CHECKS.md).

Then it does these steps, and stops if a notarization fails or is not accepted:

1. It builds with `script/package_dmg.sh`. That script signs inside-out, with the hardened runtime and a secure timestamp. It notarizes and
   staples the app, puts it in a DMG whose window shows the app beside the Applications folder (laid out by dmgbuild from
   `script/dmg_settings.py`; `uvx` fetches it the first time), signs, notarizes and staples the DMG, and checks it with Gatekeeper. The
   output is `dist/Right-Here-<version>.dmg`, its `.sha256` and `-symbols.zip`: the programs with the names of their functions, which the app is
   shipped without. `atos -o <program> -l <load address> <address>` reads a crash report of that version with them.
2. It compares the team that signed the DMG with the one that signed the latest release. Installed copies refuse an update of another team. Then it
   tags `v<version>`. The tag, the commit in the tap and the one on the website carry the name and the noreply address of the released commit, never the one in git’s own settings.
3. It makes the GitHub release, with the versioned DMG, its checksum, an identical copy named `Right-Here.dmg` for the website’s permanent download link, and the section of `CHANGELOG.md` in its notes.
   Installed copies offer this release from that moment. They read `release.json`, which the script attaches: the version, the changes, the oldest macOS and
   the size of the DMG. A release without that file stops every update check. The script asks for it as an installed copy does, and says when it is wrong. 1.5.0
   and 1.5.1 read GitHub's description of the release instead, up to the hidden comment `<!-- right-here macos=15.0 -->`. Start each item of the changelog
   with its name in bold, which reads well alone: when the section is longer than 900 characters, installed copies show the names of the first eight items and
   a link to the page, where the whole section follows. The button of the update is under these lines, and with the whole section it is out of sight.
4. It puts a "superseded" banner on the release that `SUPERSEDES` names.
5. It writes the new version and the DMG's checksum into `packaging/homebrew/right-here.rb`, and the tag and the checksum of GitHub's
   source archive of the tag into `rh.rb`.
6. It copies both to the tap (`TAP`, by default `<owner>/homebrew-tap`) and pushes it, with the author of the released commit, which must be a GitHub noreply address.
7. It runs `script/publish_site_release.py`. This reads the actual latest public release and the published cask, matches their
   version and DMG checksums, regenerates and checks the site in a fresh checkout, and pushes its updated links to `gh-pages`.

If the copy to the tap fails, the release is already public and its tag cannot be moved, so do not run the script again: copy
`packaging/homebrew/right-here.rb` to the tap's `Casks/` and `rh.rb` to its `Formula/` by hand, commit with this repository's identity
and push, then commit `packaging/homebrew` here.

To finish an interrupted website update after the tap is current, run `./script/publish_site_release.py --dry-run` and then
`./script/publish_site_release.py`. It reads GitHub's current release again and can be rerun after a successful update.

`NOTARY_PROFILE=… ./script/package_dmg.sh` alone builds the DMG and does not publish it. Without `NOTARY_PROFILE`, it builds a signed DMG
that is not notarized. With `SECURE_TIMESTAMP=0` as well, it needs no network once `uv` has dmgbuild: a dry run of the packaging.

If codesign says "timestamps differ", the clock of the Mac is wrong. Turn on Date & Time › Set time and date automatically.

## What the repository protects

Two rulesets keep what has been published: `main` cannot be force-pushed or deleted, and a `v*` tag cannot be moved or deleted. A release
that fails after its tag was pushed is fixed with the next patch version, not by moving the tag.

Before pushing anything that was written outside this repository, scan it for what must not be public, as `script/verify_public_safety.sh`
does for the working tree: a file committed once stays in every clone even after it is removed.

## Right Here for Finder (TestFlight)

The store edition uses the RightHereStore Xcode scheme and its own StoreFinderExtension.
Increment STORE_BUILD_NUMBER in project.yml for each upload. STORE_MARKETING_VERSION is independent of the direct release.
Run `./script/archive_mas.sh --check` to build and verify an ad hoc signed pair.
Look at its window with `./script/preview_store.sh <picture.png> [language] [--dark] [--minimum] [--show <state>]`, which draws it offscreen from sample data, and try it
in the real Finder with `gh workflow run ci.yml --ref <branch> -f desktop=built -f only=store`. `./script/store_gallery.sh <folder>` makes the pictures of its App Store page.

For distribution, supply MAS_APP_SIGN_IDENTITY, MAS_INSTALLER_SIGN_IDENTITY, MAS_APP_PROVISIONING_PROFILE and
MAS_EXT_PROVISIONING_PROFILE in the release shell. Use a Mac App Store profile for each store identifier.
Set ASC_API_KEY_ID and ASC_API_ISSUER_ID for validation and upload; ASC_KEY_PATH selects a key outside altool's usual locations.

```sh
./script/archive_mas.sh --package
./script/archive_mas.sh --validate
./script/archive_mas.sh --upload
```

The signed installer is written under dist/store. To verify distribution, set `ASC_BETA_GROUP_ID` to the
group ID from its TestFlight page URL, and `ASC_KEY_PATH` to the team API key file. To verify specific
testers too, supply their addresses as a comma-separated `ASC_TESTER_EMAILS` in the release environment.

```sh
./script/archive_mas.sh --verify-testflight --wait 900
```

The check reads the macOS version and build number from project.yml, checks that Apple has enabled internal
testing, and looks up the build in the specified automatic group's list. It checks all requested accounts for
group membership. A successful result confirms availability through TestFlight. Installation and automatic
updates on each Mac are controlled by its tester. Omit `--wait` to check once. Exit 3 means processing or a
temporary API interruption is still pending. Other failures need attention.
