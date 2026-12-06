# Releasing Ash

Releases run locally on an Apple silicon Mac with macOS 26+ whose keychain holds
the Developer ID Application certificate (the signing certificate never goes to
CI).

## Prerequisites

- Keychain signing identity exported as `ASH_SIGN_IDENTITY`
- App Store Connect API key exported as `ASC_KEY_ID`, `ASC_ISSUER_ID`, and `ASC_PRIVATE_KEY_PATH`
- `gh` logged in with push access to `brandraft/ash` and `brandraft/homebrew-tap`
- `cargo`, `jq`, and `python3`

## Cut a release

1. Bump `CFBundleShortVersionString` in `Resources/Info.plist`, commit, and push to `origin/main`.
2. Run:

```sh
./scripts/release.sh 0.2.2 "Short summary of what changed."
```

The second argument is optional. `release.sh` tests, builds, signs, notarizes,
staples, verifies the mounted DMG, creates GitHub release `v<version>` with
`Ash.dmg`, and updates `Casks/ash.rb` in `brandraft/homebrew-tap`.

## Homebrew tap only

To re-sync `brandraft/homebrew-tap` from an already-published GitHub release
(or preview the diff with `--dry-run`):

```sh
./scripts/update-homebrew.sh --dry-run 0.2.2
./scripts/update-homebrew.sh 0.2.2
```

Never replace `Ash.dmg` on an already-published tag—changing the asset breaks
Homebrew's SHA-256 verification. Cut a patch release instead.

## Official `homebrew/cask` (optional later)

`Casks/ash.rb` is already formatted for `homebrew/cask` (signed, notarized,
`livecheck`, `depends_on arch: :arm64`, `depends_on macos: :tahoe`, `uninstall`,
`zap`). Once `brandraft/ash` clears Homebrew's GitHub notability threshold
(75+ stars for a third-party PR, 225+ for a self-submission), copy `Casks/ash.rb`
to `Casks/a/ash.rb` in `Homebrew/homebrew-cask` and verify with:

```sh
brew audit --new --cask ash
brew style --fix ash
```
