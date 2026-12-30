#!/usr/bin/env bash
#
# Everything CI runs, on this Mac: build, tests, the localization catalog, the window's control styles, the config schema, the docs
# check (commands and links), the evaluation doc against its harness, the public-safety check and the app builds. It is for a release and for a
# time without CI; from day to day CI does this work (docs/development/WORKFLOW.md).
# Nothing here touches your home directory, Finder or installed apps.

set -euo pipefail
# One heavy command at a time on this Mac (script/heavy.sh).
[[ -n "${HEAVY_LOCK_HELD:-}" || "${CI:-}" == true ]] || exec "$(dirname "${BASH_SOURCE[0]}")/heavy.sh" "${BASH_SOURCE[0]}" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Say what is missing before the long steps, not after the build and the tests.
command -v uv >/dev/null || { echo "error: uv is not installed, and the checks after the tests run on it. Install it with: brew install uv" >&2; exit 1; }
# `xcodebuild` exists on every Mac, as a shim that fails unless a full Xcode is selected, so ask it for its version.
xcodebuild -version >/dev/null 2>&1 && have_xcode=1 || have_xcode=0

./script/verify_static.sh
swift build ${JOBS:+-j $JOBS}
uv run script/verify_config_schema.py
uv run script/verify_docs.py
# The sync latency benchmark measures wall time. Keep its original workload and deadline,
# and give it a separate run so other test suites do not consume the same CPU time.
swift test ${JOBS:+-j $JOBS} --skip SyncCopyCostTests
swift test ${JOBS:+-j $JOBS} --filter SyncCopyCostTests
# The app and the Finder extension are not part of the package: build them too (ad hoc signed, into dist/), so a
# broken target, project setting or entitlement file fails here and not at the next local install.
if command -v xcodegen >/dev/null && [[ "$have_xcode" == 1 ]]; then
    ./script/build_app.sh >/dev/null
    MAS_CHECK_DERIVED_DATA="$PWD/.build/xcode" ./script/archive_mas.sh --check
    # CI builds with the oldest supported Xcode; build with it here too when it is installed.
    ./script/build_floor.sh
    # The pictures of a release (README, website) are rendered by this harness, which links the window's views and the catalog's
    # sentences: a sentence taken out of the catalog broke it after the gate had passed. One page, rendered off screen.
    picture="$(mktemp -d)/check.png"
    ./script/preview_setup.sh "$picture" en --demo >/dev/null
    ./script/preview_setup.sh "$picture" en --demo --real-controls >/dev/null
    ./script/preview_store.sh "$picture" en --show empty --extension-off --no-folder >/dev/null
    rm -rf "$(dirname "$picture")"
    echo "ok: the preview harness builds and renders with stand-ins and native controls"
else
    echo "note: xcodegen or a full Xcode (not only the Command Line Tools) is missing, so the app and extension were not built" >&2
fi
