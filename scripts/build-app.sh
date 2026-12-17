#!/usr/bin/env bash
# Builds the Rust core, generates the Xcode project, builds SafariAdblock.app (Release) and
# installs it, with its content blocker extension, to ~/Applications.
#
# Safari tracks extensions by registration, so several copies of the app on disk (a build
# folder, an old install) confuse it. This script removes every earlier registration of this
# app's extensions and leaves exactly one: ~/Applications/SafariAdblock.app.
#
# Needs apple/Local.xcconfig with DEVELOPMENT_TEAM (see apple/Local.xcconfig.example).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

app_id=io.github.bavanchun.safariadblock
install_dir="$HOME/Applications"
installed="$install_dir/SafariAdblock.app"
derived="$root/build/xcode"
built="$derived/Build/Products/Release/SafariAdblock.app"
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

if ! grep -Eq '^DEVELOPMENT_TEAM *= *[A-Z0-9]{10} *$' apple/Local.xcconfig 2>/dev/null; then
  echo "error: apple/Local.xcconfig is missing or has no DEVELOPMENT_TEAM; copy apple/Local.xcconfig.example" >&2
  exit 1
fi

# Registered paths of this app's extensions only (never other apps').
registered_paths() {
  pluginkit -m -v -i "$app_id.ContentBlocker1" 2>/dev/null | awk -F'\t' 'NF >= 4 {print $NF}' || true
}

scripts/build-xcframework.sh

xcodegen generate --spec apple/project.yml --quiet

xcodebuild -project apple/SafariAdblock.xcodeproj -scheme SafariAdblock -configuration Release \
  -destination "generic/platform=macOS" -derivedDataPath "$derived" -allowProvisioningUpdates -quiet build

# Xcode registers the build product; drop that and any older install before installing.
while IFS= read -r appex; do
  [[ -n "$appex" ]] && { pluginkit -r "$appex" || true; }
done < <(registered_paths)
"$lsregister" -u "$built" 2>/dev/null || true
"$lsregister" -u "$installed" 2>/dev/null || true

mkdir -p "$install_dir"
rm -rf "$installed"
ditto "$built" "$installed"
codesign --verify --deep --strict "$installed"

"$lsregister" -f "$installed"
pluginkit -a "$installed/Contents/PlugIns/ContentBlocker1.appex"

paths="$(registered_paths | sort -u)"
count="$(printf '%s\n' "$paths" | grep -c . || true)"
if [[ "$count" -ne 1 || "$paths" != "$installed/Contents/PlugIns/ContentBlocker1.appex" ]]; then
  echo "error: expected exactly one registered extension under $install_dir, found $count:" >&2
  printf '%s\n' "$paths" >&2
  exit 1
fi
echo "installed $installed"
