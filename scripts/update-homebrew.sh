#!/bin/sh
# Updates Casks/ash.rb in brandraft/homebrew-tap to <version>.
# Computes the SHA-256 from a local DMG, accepts a 64-char SHA-256 directly,
# or reads the published v<version> GitHub release asset when omitted.
# Needs gh (authenticated with push access to the tap) and git.
set -eu

tap_repo=${ASH_TAP_REPO:-brandraft/homebrew-tap}
ash_repo=${ASH_REPO:-brandraft/ash}
dry_run=0
fail() { echo "homebrew: $*" >&2; exit 1; }

usage() {
  echo "usage: scripts/update-homebrew.sh [--dry-run] <version> [path/to/Ash.dmg | sha256]" >&2
  exit 1
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry_run=1; shift ;;
    -h|--help) usage ;;
    -*) fail "unknown option: $1" ;;
    *) break ;;
  esac
done

[ $# -ge 1 ] && [ $# -le 2 ] || usage
version=$1
source=${2:-}

case "$version" in
  v*) fail "pass version without leading 'v', e.g. ${version#v}" ;;
  ''|*[!0-9A-Za-z._-]*) fail "invalid version: $version" ;;
esac

hash_file() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  elif command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    fail "need shasum or sha256sum"
  fi
}

is_sha256() {
  printf '%s' "$1" | grep -Eq '^[0-9a-f]{64}$'
}

if [ -z "$source" ]; then
  digest=$(gh release view "v$version" --repo "$ash_repo" --json assets \
    --jq '.assets[] | select(.name == "Ash.dmg") | .digest // empty')
  sha256=${digest#sha256:}
  if ! is_sha256 "$sha256"; then
    dl_tmp=$(mktemp -d)
    trap 'rm -rf "$dl_tmp"' EXIT
    gh release download "v$version" --repo "$ash_repo" --pattern Ash.dmg --dir "$dl_tmp"
    sha256=$(hash_file "$dl_tmp/Ash.dmg")
    rm -rf "$dl_tmp"
    trap - EXIT
  fi
elif [ -f "$source" ]; then
  sha256=$(hash_file "$source")
elif is_sha256 "$source"; then
  sha256=$source
else
  fail "expected a DMG path or 64-char sha256, got: $source"
fi

is_sha256 "$sha256" || fail "could not determine a valid sha256 for v$version"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

gh repo clone "$tap_repo" "$tmp" -- --quiet --depth 1
cask=$tmp/Casks/ash.rb
[ -f "$cask" ] || fail "missing Casks/ash.rb in $tap_repo"

awk -v ver="$version" -v sha="$sha256" '
  /^  version "/ { print "  version \"" ver "\""; v = 1; next }
  /^  sha256 "/  { print "  sha256 \"" sha "\""; s = 1; next }
  { print }
  END { if (!v || !s) exit 2 }
' "$cask" > "$cask.tmp" || fail "could not locate version/sha256 lines in Casks/ash.rb"
mv "$cask.tmp" "$cask"

if git -C "$tmp" diff --quiet Casks/ash.rb; then
  echo "homebrew: $tap_repo is already at $version ($sha256)"
  exit 0
fi

if [ "$dry_run" -eq 1 ]; then
  git -C "$tmp" diff Casks/ash.rb
  exit 0
fi

git -C "$tmp" add Casks/ash.rb
git -C "$tmp" commit -q -m "Update ash to $version"
git -C "$tmp" push -q origin HEAD:main
echo "homebrew: updated $tap_repo to $version ($sha256)"
