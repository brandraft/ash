#!/bin/sh
# Packs build/Ash.app into build/Ash.dmg: a Finder window whose background
# shows Ash, an arrow and Applications, with Ash's icon on the volume.
# Signs the DMG too when $ASH_SIGN_IDENTITY is set.
set -eu
cd "$(dirname "$0")/.."
[ -d build/Ash.app ] || ./scripts/bundle.sh
venv=build/dmgbuild
if [ ! -x "$venv/bin/dmgbuild" ]; then
  python3 -m venv "$venv"
  "$venv/bin/pip" install --quiet --disable-pip-version-check --only-binary :all: --require-hashes -r scripts/dmg/requirements.txt
fi
rm -f build/Ash.dmg
"$venv/bin/dmgbuild" -s scripts/dmg/settings.py -D app=build/Ash.app -D icon=build/Ash.app/Contents/Resources/Ash.icns \
  -D background=Resources/dmg-background.tiff Ash build/Ash.dmg > /dev/null
if [ -n "${ASH_SIGN_IDENTITY:-}" ]; then
  codesign --timestamp --sign "$ASH_SIGN_IDENTITY" build/Ash.dmg
fi
echo "built build/Ash.dmg ($(du -h build/Ash.dmg | cut -f1))"
