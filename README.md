<p align="center"><img src="docs/icon.png" width="96" height="96" alt="Ash app icon"></p>

<h1 align="center">Ash</h1>

<p align="center">A fast, accurate, native launcher for macOS.</p>

<p align="center">
  <a href="https://github.com/brandraft/ash/releases/latest/download/Ash.dmg"><b>Download Ash</b></a><br>
  <sub>Apple silicon · macOS 26 or later · signed and notarized</sub>
</p>

<p align="center"><img src="docs/apps-dark.png" width="600" alt="Ash showing app results"></p>

Ash opens apps and System Settings panes, calculates and converts, opens URLs
and searches the web. It is fast and stays fast: it finds apps on disk instead
of trusting an index, runs nothing until you open it, and caps everything that
grows.

## Use

| | |
|---|---|
| ⌥Space | Open or close Ash. If another launcher uses ⌥Space, turn its shortcut off |
| ↑ ↓, ⌃P ⌃N, Tab | Move the selection |
| ↩ | Open the result, or copy a calculation |
| ⌘↩ | Search the web for what you typed |
| Esc | Clear, then close |
| ⌘, | Settings: the shortcut (⌥Space or ⌘Space) and Open at Login |

Ash learns what you pick. Open Visual Studio Code after typing `c`, and `c`
finds it first next time.

<p align="center">
  <img src="docs/initials-dark.png" width="296" alt="Typing actmon finds Activity Monitor">
  <img src="docs/conversion-light.png" width="296" alt="72f to c converts to Celsius">
</p>

```
2(3+4)                    14
20% of 50                 10
5 km in miles             3.10686 mi
72f to c                  22.2222 °C
1 TB / 100 Mbps to hours  22.2222 h
$100 to eur               89.57 €
```

Ash only answers when something is calculated, and gives no answer rather than
a wrong one when a sum could be read two ways. Currency rates are the European
Central Bank's daily rates.

To change the search engine (`%s` is the query):

```sh
defaults write dev.brandraft.ash SearchEngineURL 'https://duckduckgo.com/?q=%s'
defaults write dev.brandraft.ash SearchEngineName 'DuckDuckGo'
```

## Install

Open the DMG and drag Ash to Applications. Ash opens at login only from
Applications. To update, quit Ash and do the same with a newer DMG.

To uninstall, quit Ash from its menu bar item, delete it, and remove its data:

```sh
rm -rf ~/Library/Application\ Support/Ash ~/Library/Caches/Ash
defaults delete dev.brandraft.ash
```

## Privacy

Ash has no analytics or tracking. Its only network request fetches currency
rates from the European Central Bank. Web searches open in your browser.

## Building from source

Requires an Apple silicon Mac with macOS 26+, Xcode 26+, Rust and jq.

```sh
./scripts/build-numbat.sh   # the calculator, as a static library
swift test -c release
./scripts/bundle.sh         # build/Ash.app, ad hoc signed
```

Set `ASH_SIGN_IDENTITY` to sign with your own certificate.
`./scripts/make-dmg.sh` packs `build/Ash.dmg`, and `./scripts/release.sh <version>`
tests, signs, notarizes and publishes a release (it needs a Developer ID and an
App Store Connect API key). `ASH_DEV=1 ./scripts/bundle.sh` adds `--bench`,
`--snapshot` and `--keys`, for latency, screenshots and a keyboard test.

## License

- **Source code:** MIT. See [`LICENSE`](LICENSE).
- **Artwork:** the app icon in `icon/` and the README images in `docs/` are
  owned by Brandraft. All rights reserved; reuse requires permission and attribution.
- **Third party:** the calculator is [Numbat](https://github.com/sharkdp/numbat)
  (MIT or Apache 2.0); About Ash lists every compiled-in crate and its license.
  The top-level domain list comes from [IANA](https://data.iana.org/TLD/tlds-alpha-by-domain.txt).
