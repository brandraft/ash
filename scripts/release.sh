#!/bin/sh
# Publishes Ash <version>: tests, builds, signs with Developer ID, notarizes
# and staples the app and the DMG, checks what it built, then tags
# v<version> and makes a GitHub release with Ash.dmg.
# Runs on a Mac whose keychain holds the signing identity; the certificate
# never goes to CI. Needs $ASH_SIGN_IDENTITY, the notarize.sh key variables,
# gh, cargo, jq and python3.
set -eu
cd "$(dirname "$0")/.."
version=${1:?usage: scripts/release.sh <version>, e.g. 0.2.0}
: "${ASH_SIGN_IDENTITY:?set it to your Developer ID Application identity}"
unset ASH_DEV
fail() { echo "release: $*" >&2; exit 1; }

[ -z "$(git status --porcelain)" ] || fail "working tree is dirty"
[ "$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)" = "$version" ] || fail "Info.plist says another version"
git fetch -q origin main --tags
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || fail "HEAD is not origin/main"
! git rev-parse -q --verify "refs/tags/v$version" >/dev/null || fail "v$version is already tagged"
sha=$(git rev-parse HEAD)
build=$(date -u +%Y%m%d%H%M)

cargo test --release --locked --manifest-path numbat-ffi/Cargo.toml
./scripts/build-numbat.sh
swift test -c release
ASH_BUILD_NUMBER=$build ./scripts/bundle.sh
! grep -q "is answered once the calculator arrives" build/Ash.app/Contents/MacOS/Ash || fail "development tools are compiled in"
./scripts/notarize.sh build/Ash.app
./scripts/make-dmg.sh
./scripts/notarize.sh build/Ash.dmg

# Check the DMG as a downloader gets it.
codesign --verify --strict --deep build/Ash.app
spctl --assess --type execute build/Ash.app
spctl --assess --type open --context context:primary-signature build/Ash.dmg
mount=$(mktemp -d)
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$mount" build/Ash.dmg
trap 'hdiutil detach -quiet "$mount" 2>/dev/null || true' EXIT
cmp -s "$mount/Ash.app/Contents/Resources/Ash.icns" Resources/Ash.icns || fail "the DMG's app icon is not Resources/Ash.icns"
[ -f "$mount/.background.tiff" ] && [ -f "$mount/.VolumeIcon.icns" ] && [ -L "$mount/Applications" ] \
  || fail "the DMG's window layout is missing"
[ "$(plutil -extract CFBundleShortVersionString raw "$mount/Ash.app/Contents/Info.plist")" = "$version" ] || fail "wrong version in the DMG"
codesign --verify --strict --deep "$mount/Ash.app"
xcrun stapler validate -q "$mount/Ash.app"
hdiutil detach -quiet "$mount"
trap - EXIT

gh release create "v$version" build/Ash.dmg --target "$sha" --title "Ash $version" \
  --notes "Ash $version (build $build). Apple silicon, macOS 26 or later. Signed with Developer ID and notarized by Apple: open the DMG and drag Ash to Applications."
echo "published v$version ($(git rev-parse --short HEAD), build $build)"
