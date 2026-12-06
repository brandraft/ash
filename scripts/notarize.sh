#!/bin/sh
# Notarizes a signed Ash.app or Ash.dmg and staples the ticket to it, so it
# opens without a Gatekeeper warning, offline too.
# Needs an App Store Connect API key: ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY_PATH.
set -eu
target=$1
: "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}" "${ASC_PRIVATE_KEY_PATH:?}"
upload=$target
if [ -d "$target" ]; then # an .app is uploaded as a zip
  upload=$(mktemp -d)/$(basename "$target").zip
  ditto -c -k --keepParent "$target" "$upload"
fi
xcrun notarytool submit "$upload" --wait \
  --key "$ASC_PRIVATE_KEY_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID"
xcrun stapler staple -q "$target"
xcrun stapler validate -q "$target"
echo "notarized $target"
