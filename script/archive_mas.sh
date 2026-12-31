#!/usr/bin/env bash
# Build the standalone sandboxed edition. See docs/development/RELEASING.md.
set -euo pipefail
# One heavy command at a time on this Mac (script/heavy.sh).
if [[ "${1:-}" == --check || "${1:-}" == --package ]] && [[ -z "${HEAVY_LOCK_HELD:-}" && "${CI:-}" != true ]]; then
  exec "$(dirname "${BASH_SOURCE[0]}")/heavy.sh" "${BASH_SOURCE[0]}" "$@"
fi
cd "$(dirname "${BASH_SOURCE[0]}")/.."
work="$PWD/.build/xcode-store"
if [[ "${1:-}" == --check ]]; then work="${MAS_CHECK_DERIVED_DATA:-$work-check}"; fi
log="$work/store-build.log"
app="$work/Build/Products/Release/Right Here for Finder.app"
extension="$app/Contents/PlugIns/StoreFinderExtension.appex"
version=$(awk '$1 == "STORE_MARKETING_VERSION:" {gsub(/"/,"",$2); print $2}' project.yml)
number=$(awk '$1 == "STORE_BUILD_NUMBER:" {print $2}' project.yml)
pkg="${MAS_PKG_PATH:-$PWD/dist/store/RightHere-for-Finder-$version+$number.pkg}"
app_id=com.boyugou.righthere.store
app_ent=Apps/RightHere/RightHereAppStore.entitlements
extension_ent=Apps/FinderExtension/FinderExtensionAppStore.entitlements

preflight() {
  for tool in xcodegen xcodebuild codesign productbuild xcrun security uv; do
    command -v "$tool" >/dev/null || { echo "error: $tool is not installed" >&2; return 1; }
  done
  [[ -n "$version" && -n "$number" && -f "$app_ent" && -f "$extension_ent" ]]
}

build() {
  preflight
  mkdir -p "$work"
  xcodegen generate --quiet
  if ! xcodebuild ${JOBS:+-jobs $JOBS} ${JOBS:+SWIFT_USE_PARALLEL_WHOLE_MODULE_OPTIMIZATION=NO} -project RightHere.xcodeproj -scheme RightHereStore -configuration Release \
    -derivedDataPath "$work" CODE_SIGNING_ALLOWED=NO build >"$log" 2>&1; then
    tail -n 65 "$log" >&2
    return 1
  fi
  [[ -d "$extension" && ! -e "$app/Contents/Helpers/rh" ]]
  bash script/verify_macos_target.sh "$app" "$extension"
  # Xcode registers the build product even when code signing is disabled. Leave the installed
  # app available to Finder without advertising additional copies in DerivedData.
  local lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  "$lsregister" -u "$app" >/dev/null 2>&1 || true
  swift - "$app_id" "$app" <<'SWIFT'
import AppKit

let product = URL(fileURLWithPath: CommandLine.arguments[2]).resolvingSymlinksInPath()
let matches = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: CommandLine.arguments[1])
if matches.contains(where: { $0.resolvingSymlinksInPath().path == product.path }) {
    FileHandle.standardError.write(Data("Store build product is still registered with Launch Services.\n".utf8))
    exit(1)
}
SWIFT
}

sign_component() {
  local bundle="$1" identifier="$2" entitlements="$3" profile="$4"
  local embedded="$bundle/Contents/embedded.provisionprofile"
  local info="$bundle/Contents/Info.plist"
  [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$info")" == "$identifier" ]]
  [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$info")" == "$version" ]]
  [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$info")" == "$number" ]]
  rm -f "$embedded"
  if [[ "$identity" != "-" ]]; then
    security cms -D -i "$profile" -o "$scratch/profile.plist"
    uv run --no-project python - "$scratch/profile.plist" "$entitlements" "$identifier" "$scratch/sign.plist" <<'PY'
import plistlib, sys
from pathlib import Path

profile, source, identifier, output = sys.argv[1:]
grants = plistlib.loads(Path(profile).read_bytes())["Entitlements"]
team = grants["com.apple.developer.team-identifier"]
if grants["com.apple.application-identifier"] != f"{team}.{identifier}":
    sys.exit(f"Provisioning profile does not match {identifier}")
entitlements = plistlib.loads(Path(source).read_text().replace("$(TeamIdentifierPrefix)", f"{team}.").encode())
for key in ("com.apple.application-identifier", "com.apple.developer.team-identifier"):
    entitlements[key] = grants[key]
Path(output).write_bytes(plistlib.dumps(entitlements))
PY
    install -m 644 "$profile" "$embedded"
  else
    # An ad hoc signature has no team, and the shared folder belongs to one: the app and its extension work without it, each with its own settings.
    grep -v TeamIdentifierPrefix "$entitlements" > "$scratch/sign.plist"
  fi
  entitlements="$scratch/sign.plist"
  codesign --force --options runtime --sign "$identity" --entitlements "$entitlements" "$bundle"
}

case "${1:-}" in
  --preflight) preflight ;;
  --check|--package)
    mode="$1"
    identity=-
    if [[ "$mode" == --package ]]; then
      # Installer payloads are owned by root after installation. A private caller umask
      # must not keep other accounts from reading the code signature.
      umask 022
      identity=${MAS_APP_SIGN_IDENTITY:?Set the Apple Distribution signing identity}
      : "${MAS_INSTALLER_SIGN_IDENTITY:?Set the distribution installer identity}"
      : "${MAS_APP_PROVISIONING_PROFILE:?Set the store app profile path}"
      : "${MAS_EXT_PROVISIONING_PROFILE:?Set the store extension profile path}"
      [[ "$identity" != "-" && -r "$MAS_APP_PROVISIONING_PROFILE" && -r "$MAS_EXT_PROVISIONING_PROFILE" ]]
    fi
    build
    scratch=$(mktemp -d)
    trap 'rm -rf "$scratch"' EXIT
    sign_component "$extension" "$app_id.FinderExtension" "$extension_ent" "${MAS_EXT_PROVISIONING_PROFILE:-}"
    sign_component "$app" "$app_id" "$app_ent" "${MAS_APP_PROVISIONING_PROFILE:-}"
    codesign --verify --deep --strict "$app"
    if [[ "$mode" == --package ]]; then
      # Inspect what was signed, not just the input plists. An extension signed by
      # another team or with a different group cannot receive the app's grants.
      uv run script/verify_store_signature.py "$app" "$extension"
      mkdir -p "$(dirname "$pkg")"
      productbuild --component "$app" /Applications --sign "$MAS_INSTALLER_SIGN_IDENTITY" "$pkg"
    fi
    ;;
  --validate|--upload)
    [[ -f "$pkg" ]] || { echo "Build the signed store package first: $pkg" >&2; exit 1; }
    auth=(--api-key "${ASC_API_KEY_ID:?Set the API key ID}" --api-issuer "${ASC_API_ISSUER_ID:?Set the issuer ID}")
    if [[ -n "${ASC_KEY_PATH:-}" ]]; then auth+=(--p8-file-path "$ASC_KEY_PATH"); fi
    xcrun altool "${1}-app" -f "$pkg" --type osx "${auth[@]}"
    ;;
  --verify-testflight)
    shift
    exec uv run --script script/verify_testflight.py "$app_id" "$version" "$number" "$@"
    ;;
  *) echo "Usage: $0 --preflight | --check | --package | --validate | --upload | --verify-testflight [--wait SECONDS]" >&2; exit 2 ;;
esac
