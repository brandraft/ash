<p align="center"><img src="docs/icon.png" width="96" height="96" alt="Ash app icon"></p>

<h1 align="center">Ash</h1>

<p align="center">A fast, accurate, native launcher for macOS.</p>

<p align="center">
  <a href="https://github.com/brandraft/ash/releases/latest/download/Ash.dmg"><b>Download Ash</b></a><br>
  <sub>Apple silicon · macOS 26 or later · signed and notarized</sub>
</p>

<p align="center"><img src="docs/apps-dark.png" width="600" alt="Ash showing app results"></p>

Press ⌥Space, type a few letters, and press Return.

## Install

With [Homebrew](https://brew.sh):

```sh
brew install --cask brandraft/tap/ash
```

Or open `Ash.dmg` above and drag Ash to Applications.

To update, run `brew upgrade --cask ash` or replace Ash from a newer DMG.

To uninstall with Homebrew, run `brew uninstall --cask --zap ash`. If you
installed from the DMG, quit Ash from its menu bar item, delete it, and remove
its data:

```sh
rm -rf ~/Library/Application\ Support/Ash ~/Library/Caches/Ash
defaults delete dev.brandraft.ash
```

## Privacy

Ash has no analytics or tracking. It goes online only to fetch currency rates
from the European Central Bank.

## Building from source

Requires an Apple silicon Mac with macOS 26+, Xcode 26+, Rust and jq.

```sh
./scripts/build-numbat.sh   # the calculator, as a static library
swift test -c release
./scripts/bundle.sh         # build/Ash.app, ad hoc signed
```

## License

- **Source code:** MIT. See [`LICENSE`](LICENSE).
- **Artwork:** the app icon in `icon/` and the README images in `docs/` are
  owned by Brandraft. All rights reserved; reuse requires permission and attribution.
- **Third party:** the calculator is [Numbat](https://github.com/sharkdp/numbat)
  (MIT or Apache 2.0); About Ash lists every compiled-in crate and its license.
  The top-level domain list comes from [IANA](https://data.iana.org/TLD/tlds-alpha-by-domain.txt).
