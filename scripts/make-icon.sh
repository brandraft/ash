#!/bin/sh
# Renders docs/icon.png, the README's icon, from icon/Ash.icon. bundle.sh
# compiles the app's icon from the same file. Edit it in Icon Composer.
set -eu
cd "$(dirname "$0")/.."
"$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool" icon/Ash.icon \
  --export-image --output-file docs/icon.png --platform macOS --rendition Default --width 256 --height 256 --scale 2
echo "wrote docs/icon.png"
