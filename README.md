<p align="center"><img src="docs/icon.png" width="128" alt="Ash icon"></p>

# Ash

A native launcher for macOS. Today it opens apps and System Settings panes,
calculates and converts, opens URLs and searches the web, fast enough to answer
within a single frame. It grows one capability at a time, never at the cost of
speed.

<p align="center"><img src="docs/apps-dark.png" width="600" alt="Ash showing app results"></p>
<p align="center">
  <img src="docs/initials-dark.png" width="296" alt="Typing actmon finds Activity Monitor">
  <img src="docs/conversion-light.png" width="296" alt="72f to c converts to Celsius">
</p>

## Why

Launchers tend to start fast and get slower. Spotlight trusts an index that can
silently drop apps. Raycast and Sol grew extension runtimes and background work
that show up as memory and wakeups. Ash is built around a few rules instead:

- **Find apps on disk, not in an index.** Ash walks the folders apps live in
  (`/Applications`, `~/Applications`, `/System/Applications`, CoreServices, the
  Safari cryptex, apps inside Xcode) and resolves symlinks. A rescan runs each
  time Ash opens, in the background, and costs a directory listing plus a `stat`
  per app.
- **Nothing runs unless you open Ash.** No timers, no file watchers, no polling.
  Currency rates refresh when you open Ash and they are over 12 hours old.
- **Everything that grows has a cap.** Usage history decays with a two-week
  half-life and is capped at 1,000 items and 1,000 queries. The calculator
  evaluates every keystroke on a throwaway copy of its context, so memory does
  not grow with use.
- **One process, native code.** AppKit and Swift for the app; the calculator is
  [Numbat](https://numbat.dev) compiled in as a static Rust library.

## Measured

On a Mac mini (M4), macOS 27, release build, 145 apps and settings panes:

| | Ash | Sol 2.1.364 | Raycast 2 |
|---|---|---|---|
| Memory, idle (physical footprint) | **35 MB** | 130 MB | 186 MB (3 processes) |
| Wakeups in the first 2½ minutes | **2–30** | 147 | 1,160 |
| App size | **4 MB** | 38 MB | 269 MB |

All three were measured the same way after a fresh launch, Sol and Raycast
before any setup. Ash has no timers; its wakeups are messages from the system.
After heavy use (six rounds of the typing benchmark below) Ash settles at
42 MB and stays there.

Inside Ash, typing at 16 keys a second through 12 queries
(`Ash --bench out.json`, time from setting the text until the frame is handed
to the window server):

| | median | p95 | max |
|---|---|---|---|
| Keystroke to results drawn | 7.2 ms | 12.0 ms | 23.6 ms |
| Hotkey to panel drawn | 11.7 ms | 12.5 ms | 19.9 ms |

That is with the main thread on efficiency cores, which is where macOS puts a
background app's short bursts; back-to-back keystrokes on performance cores
take about 1 ms. Ranking one query against 565 names takes 0.16 ms and a
calculation 0.36 ms.

Accuracy is covered by a fixed set of 51 queries against 113 real app and
settings names: prefixes, words inside names (`chrome`), initials (`vsc`,
`gc`, `1p`), word pieces (`actmon`, `screen sh`), former names
(`system preferences`), settings panes (`wifi`) and typos (`safri`, `chorme`,
`calandar`). See [RankingTests.swift](Tests/AshCoreTests/RankingTests.swift).

## Install

**[Download Ash (Ash.dmg)](https://github.com/brandraft/ash/releases/latest/download/Ash.dmg)**:
Apple silicon, macOS 26 or later. It is signed with Developer ID and notarized
by Apple.

Open the DMG, drag Ash to Applications and open it. The first launch shows a
short welcome with the shortcut and Open at Login, which is on unless you turn
it off. Ash only opens at login from an Applications folder. To update, quit
Ash and do the same with a newer DMG. A newly opened Ash quits any other copy
that is still running, so two never answer the shortcut.

To uninstall, turn off Open at Login in Settings, choose Quit Ash from its menu
bar item, delete Ash from Applications, and optionally remove its data:

```sh
rm -rf ~/Library/Application\ Support/Ash ~/Library/Caches/Ash
defaults delete dev.brandraft.ash
```

## Use

| | |
|---|---|
| ⌥Space | Open or close Ash (also Raycast's and Alfred's default: turn theirs off). Settings can make it ⌘Space instead |
| ↑ ↓, ⌃P ⌃N, Tab | Move the selection |
| ↩ | Open the app, URL or search; copy a calculation |
| ⌘↩ | Search the web for what you typed |
| ⌘V ⌘C ⌘X ⌘A ⌘Z | Edit the query as anywhere else |
| Esc | Clear, then close |
| ⌘, | Settings |

Ash learns what you pick: if you open Visual Studio Code after typing `c`, `c`
puts it first next time, under exact name matches only.

### Calculations

```
8*9, 8x9, 8 × 9, 8*9=     72
2(3+4)                    14
1 000 * 3                 3000
10 % 3                    1
2^10                      1024
1/3                       0.3333333333
20% of 50                 10
200 + 15%                 230
5 km in miles             3.10686 mi
72f to c                  22.2222 °C
1 gb in mb                1000 MB
1 TB / 100 Mbps to hours  22.2222 h
$100 to eur               89.57 €
250 sgd in gbp            145.74 £
```

A result only shows when something is calculated, so `5 km` or `3d` alone
stay searches, and anything Ash could read two ways (`1 2`, `3*10%4`) gets no
answer rather than a wrong one. `%` between two numbers is the remainder; after
a number on its own it is a percentage. Only functions that take a fixed amount
of work are evaluated (`sqrt`, `ln`, `sin`, `round`, `mod`, …), so nothing typed
can stall Ash. Currency results above use the rates of 6 November 2026. Rates
are the European Central Bank's daily reference rates, plus the official
US dollar pegs for AED, SAR, QAR, BHD, OMR and JOD.

### Settings

Settings (⌘, or the menu bar item; opening Ash.app again also shows it) has the
shortcut, ⌥Space or ⌘Space, and Open at Login. For ⌘Space, turn off Spotlight's
shortcut first; Settings links to it. The search engine is a preference:

```sh
# Use another search engine (%s is the query)
defaults write dev.brandraft.ash SearchEngineURL 'https://duckduckgo.com/?q=%s'
defaults write dev.brandraft.ash SearchEngineName 'DuckDuckGo'
```

## Build

Requires an Apple silicon Mac with macOS 26 or later, Xcode 26 or later, a
Rust toolchain and jq (the About panel's license list is generated from Cargo
metadata).

```sh
./scripts/build-numbat.sh   # the calculator, as a static library
swift test -c release       # ranking, catalog, URL and calculator tests
./scripts/bundle.sh         # build/Ash.app, ad hoc signed
```

Set `ASH_SIGN_IDENTITY` to sign with your own certificate. `./scripts/make-dmg.sh`
packs `build/Ash.dmg` with its Finder layout (it installs pinned
[dmgbuild](https://github.com/dmgbuild/dmgbuild) into a virtualenv in `build/`).
With a Developer ID Application identity and an App Store Connect API key,
`./scripts/release.sh 0.2.0` tests, builds, signs, notarizes, checks and
publishes a release. Move `Ash.app` to `/Applications` to have it open at login.

`Ash --list` prints every app and settings pane Ash can open. A development
build (`ASH_DEV=1 ./scripts/bundle.sh`) adds `--bench <file>` for the latency
numbers above, `--snapshot <dir>` for the screenshots in this README and
`--keys`, which types into the real panel, checks every shortcut, typed
calculations and the hotkey switch, and exits non-zero on a failure. `--demo`
plays the scripted walkthrough used for screen recordings.

## License

MIT. The calculator is [Numbat](https://github.com/sharkdp/numbat) (MIT or
Apache 2.0); About Ash lists every compiled-in crate and its license. The top-level domain list comes from
[IANA](https://data.iana.org/TLD/tlds-alpha-by-domain.txt).
