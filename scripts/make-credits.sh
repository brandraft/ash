#!/bin/sh
# Writes the licenses of everything compiled into Ash to the given .rtf file,
# which the About panel shows as credits. Identical license texts are printed
# once, with every crate that uses them. Needs cargo and jq.
set -eu
cd "$(dirname "$0")/.."
out=$1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
manifest=numbat-ffi/Cargo.toml
cargo metadata --format-version 1 --locked --manifest-path "$manifest" > "$tmp/meta.json"
cargo tree -e normal --prefix none --locked --target aarch64-apple-darwin --manifest-path "$manifest" \
  | sed 's/ (.*//' | sort -u | grep -v '^ash-numbat ' > "$tmp/crates"

mkdir "$tmp/texts"
while read -r name version; do
  version=${version#v}
  info=$(jq -r --arg n "$name" --arg v "$version" \
    '.packages[] | select(.name == $n and .version == $v) | "\(.manifest_path)\t\(.license // "see crate")\t\(.authors | join(", "))"' "$tmp/meta.json")
  dir=$(dirname "$(printf '%s' "$info" | cut -f1)")
  license=$(printf '%s' "$info" | cut -f2)
  authors=$(printf '%s' "$info" | cut -f3)
  found=0
  for file in "$dir"/LICENSE* "$dir"/LICENCE* "$dir"/COPYING* "$dir"/NOTICE*; do
    [ -f "$file" ] || continue
    found=1
    sum=$(shasum -a 256 "$file" | cut -c1-16)
    [ -f "$tmp/texts/$sum" ] || cp "$file" "$tmp/texts/$sum"
    echo "$name $version" >> "$tmp/texts/$sum.users"
  done
  if [ "$found" = 0 ]; then
    # Without a license file, the MIT text below is what Ash ships for it.
    case "$license" in *MIT*) ;; *) echo "make-credits: $name $version ($license) has no license file and no MIT option" >&2; exit 1 ;; esac
    echo "$name $version, $license, by ${authors:-its authors}" >> "$tmp/unfiled"
  fi
done < "$tmp/crates"

{
  echo "Ash is MIT licensed. Its calculator is Numbat, compiled in with the Rust crates below. Their licenses follow, each text once, after the crates that use it."
  echo
  if [ -f "$tmp/unfiled" ]; then
    echo "────────"
    echo "These crates ship no license file; Ash uses them under the MIT license, whose text follows, with their authors as the copyright holders:"
    cat "$tmp/unfiled"
    echo
    # Ash's own LICENSE without its copyright line is the standard MIT text.
    grep -v '^Copyright' LICENSE
    echo
  fi
  for users in "$tmp"/texts/*.users; do
    echo "────────"
    sort -u "$users" | paste -sd ',' - | sed 's/,/, /g'
    echo
    cat "${users%.users}"
    echo
  done
} > "$tmp/credits.txt"
textutil -convert rtf -font Menlo -fontsize 10 -output "$out" "$tmp/credits.txt"
echo "wrote $out ($(wc -l < "$tmp/crates" | tr -d ' ') crates)"
