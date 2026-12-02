# 0038. Support macOS Sequoia in both Mac editions

Date: 2026-12-01. Status: accepted.

Set the deployment target to macOS 15.0 for both Apple silicon apps, both Finder extensions and the CLI.
Keep the normal Mac App Store and notarized DMG releases. A separate Sequoia build would duplicate release and
testing work. Keeping the old floor would exclude people on Sequoia who can use the same Finder workflows.

Changing the deployment target in an isolated checkout let Xcode 27.2 build all five executables without
availability errors. Each Mach-O reported a macOS 15.0 minimum. The included `Synchronization.Mutex`
requires macOS 15.0, which makes Sequoia a natural floor for the existing code.

On the Sequoia runner, the two CLI tests that looked for a Git parent all the way to the root timed out.
Foundation's [URL parent behavior](https://developer.apple.com/documentation/foundation/url/deletinglastpathcomponent())
allows appending `/..`. The Git root search now checks `/` once and finishes without requesting its parent.

The build scripts check the deployment version and architecture of the release executables. CI runs the tests
on macOS 15 and 26. The Sequoia runner failed at asset catalog compilation with the Icon Composer document,
so CI builds both editions on Tahoe and checks the resulting bundles and the bundled CLI on Sequoia.
Interactive actions still need the signed-app checks in the [release procedure](../development/RELEASING.md).
