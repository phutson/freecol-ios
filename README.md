# FreeCol for iOS

A port of [FreeCol](http://www.freecol.org/), the turn-based strategy game
based on Colonization, from Java to Swift, for iOS.

> **This is a Claude Code conversion of the FreeCol project.** The Swift
> code here was written by [Claude Code](https://claude.com/claude-code),
> Anthropic's AI coding tool, by converting FreeCol's Java code, and checked
> step by step against the original Java game (see "How the port is
> checked" below). It is not an official FreeCol release, and is not made
> or endorsed by the FreeCol Team.

The original Java version came from
<https://sourceforge.net/p/freecol/git/ci/master/tree/>.
This repository holds only what the Swift version needs: the Swift code and
the game's data files. None of the Java code is here.

## What is here

- `swift/FreeColKit/`: the game engine as a Swift package (iOS 17+, macOS 14+,
  Swift 6), with no UIKit or SwiftUI, so it builds and tests on macOS:
  - `FreeColUtil`, `FreeColXML`: Java-compatible helpers (random numbers,
    rounding, strings, hash map order) and XML reading and writing;
  - `FreeColCore`: the game model and rules;
  - `FreeColIO`, `FreeColResources`: saved games, data files and resources;
  - `FreeColServer`: turn processing and the players' commands, without a
    network;
  - `FreeColEngine`: what the user interface uses, an actor that runs a
    game (new, loaded, saved) and hands out snapshots of what the player
    sees.
- `data/`: FreeCol's rules, translations, maps, mods, images and sounds,
  unchanged from the original.
- `test/expected-data/`: tile production figures checked against the
  original game, used by the tests.
- `doc/swift-port-plan.md`: the plan for the port, with what each step
  ported and how it was checked.
- `doc/expansion-plan.md`: what comes after the port: a larger game with
  railways, in a new repository, and a web version.
- `LICENSE`: the GNU General Public License, version 2, as for FreeCol.

## Building and testing

```
cd swift/FreeColKit
swift build
swift test
```

For the iOS Simulator:

```
cd swift/FreeColKit
xcodebuild -scheme FreeColKit -destination 'generic/platform=iOS Simulator' build
```

## How the port is checked

Each step was checked against the Java game itself. Tools in the Java
repository recorded what the Java code does (`src/net/sf/freecol/tools/dump`
there), and their recordings are kept with the tests in
`swift/FreeColKit/Tests/JavaOracle`, so the tests run without Java. The tests
that compare with larger reference dumps (`build/dumps`, made by
`swift/scripts/make-reference-dumps.sh` in the Java repository) are skipped
when the dumps are not present.

## Status

The port is playable. The game model, data loading, the turn cycle, all of
the players' commands, the AI, and a new game with its map are ported and
checked against Java. An iPad app and a Mac app (Mac Catalyst, from the same
app package) play it, with sound and music. What remains (translations, the
tutorial, the victory screen, speed on large maps, release) is listed in
`doc/swift-port-plan.md`.

## Plans

FreeCol is GPL, so it can't go in the App Store. The next steps are:

- a web version;
- in a new repository built from this one, a larger game with railways
  and industry.

This repository stays a faithful port, checked against Java. See
`doc/expansion-plan.md`.

## Licence

FreeCol is free software, released under the GNU General Public License,
version 2 or (at your option) any later version. See `LICENSE`.
