#!/bin/sh
# Publishes Ash <version>: tests, builds, signs with Developer ID, notarizes
# and staples the app and the DMG, checks what it built, tags v<version>,
# publishes a GitHub release with Ash.dmg, and updates brandraft/homebrew-tap.
# Runs on a Mac whose keychain holds the signing identity; the certificate
# never goes to CI. Needs $ASH_SIGN_IDENTITY, the notarize.sh key variables,
# gh (with access to brandraft/ash and brandraft/homebrew-tap), cargo, jq
# and python3.
set -eu
cd "$(dirname "$0")/.."
version=${1:?usage: scripts/release.sh <version> [notes], e.g. 0.2.2}
summary=${2:-}
tap_repo=${ASH_TAP_REPO:-brandraft/homebrew-tap}
: "${ASH_SIGN_IDENTITY:?set it to your Developer ID Application identity}"
: "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}" "${ASC_PRIVATE_KEY_PATH:?}"
unset ASH_DEV
fail() { echo "release: $*" >&2; exit 1; }

case "$version" in
  v*) fail "pass version without leading 'v', e.g. ${version#v}" ;;
esac
[ -f "$ASC_PRIVATE_KEY_PATH" ] || fail "ASC_PRIVATE_KEY_PATH not found: $ASC_PRIVATE_KEY_PATH"
[ -z "$(git status --porcelain)" ] || fail "working tree is dirty"
[ "$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)" = "$version" ] || fail "Info.plist says another version"
git fetch -q origin main --tags
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || fail "HEAD is not origin/main"
! git rev-parse -q --verify "refs/tags/v$version" >/dev/null || fail "v$version is already tagged"
gh repo view "$tap_repo" >/dev/null 2>&1 || fail "cannot access Homebrew tap $tap_repo (check gh auth)"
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
[ -f "$mount/Ash.app/Contents/Resources/Assets.car" ] || fail "the DMG's app has no icon"
[ -f "$mount/.background.tiff" ] && [ -f "$mount/.VolumeIcon.icns" ] && [ -L "$mount/Applications" ] \
  || fail "the DMG's window layout is missing"
[ "$(plutil -extract CFBundleShortVersionString raw "$mount/Ash.app/Contents/Info.plist")" = "$version" ] || fail "wrong version in the DMG"
codesign --verify --strict --deep "$mount/Ash.app"
xcrun stapler validate -q "$mount/Ash.app"
hdiutil detach -quiet "$mount"
trap - EXIT

footer="Ash $version (build $build). Apple silicon, macOS 26 or later. Signed with Developer ID and notarized by Apple: install with \`brew install --cask brandraft/tap/ash\`, or open the DMG and drag Ash to Applications."
notes=$footer
if [ -n "$summary" ]; then
  notes=$(printf '%s\n\n%s' "$summary" "$footer")
fi

gh release create "v$version" build/Ash.dmg --target "$sha" --title "Ash $version" --notes "$notes"
if ! ./scripts/update-homebrew.sh "$version" build/Ash.dmg; then
  fail "GitHub release v$version published, but Homebrew tap update failed; rerun: ./scripts/update-homebrew.sh $version"
fi
echo "published v$version ($(git rev-parse --short HEAD), build $build)"
