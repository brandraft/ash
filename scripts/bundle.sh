#!/bin/sh
# Builds build/Ash.app. Signs with $ASH_SIGN_IDENTITY if set, otherwise ad hoc.
# ASH_DEV=1 adds the --bench, --snapshot and --keys tools.
set -eu
cd "$(dirname "$0")/.."
[ -d build/AshNumbat.xcframework ] || ./scripts/build-numbat.sh
flags=""
[ "${ASH_DEV:-}" = 1 ] && flags="-Xswiftc -DASH_DEV"
# shellcheck disable=SC2086
swift build -c release --product Ash $flags
app=build/Ash.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
# shellcheck disable=SC2086
cp "$(swift build -c release $flags --show-bin-path)/Ash" "$app/Contents/MacOS/Ash"
cp Resources/Info.plist "$app/Contents/Info.plist"
# icon/Ash.icon becomes Assets.car (light, dark, clear and tinted) and Ash.icns.
xcrun actool icon/Ash.icon --compile "$app/Contents/Resources" --app-icon Ash --include-all-app-icons \
  --output-partial-info-plist build/icon.plist --platform macosx --target-device mac \
  --minimum-deployment-target 26.0 --development-region en --enable-on-demand-resources NO \
  --errors --warnings --output-format human-readable-text > build/actool.txt || { cat build/actool.txt; exit 1; }
# The About panel shows Credits.rtf: the licenses of everything compiled in.
./scripts/make-credits.sh "$app/Contents/Resources/Credits.rtf" > /dev/null
# release.sh sets ASH_BUILD_NUMBER so every release has its own build number.
[ -n "${ASH_BUILD_NUMBER:-}" ] && plutil -replace CFBundleVersion -string "$ASH_BUILD_NUMBER" "$app/Contents/Info.plist"
# A real identity gets a secure timestamp, which notarization requires.
ts=--timestamp=none
[ -n "${ASH_SIGN_IDENTITY:-}" ] && ts=--timestamp
codesign --force --options runtime "$ts" --sign "${ASH_SIGN_IDENTITY:--}" "$app"
echo "built $app ($(du -sh "$app" | cut -f1))"
