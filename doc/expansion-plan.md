# After the port: a larger game, railways, and a web version

`swift-port-plan.md` covers the Swift port of FreeCol, which is checked
against the Java game at every step. This document plans what comes after
it:

- a larger, deeper game in a new repository, built on the Swift port;
- railways and an industrial economy;
- a web version, because the App Store can't carry a GPL game.

None of this has started. The order and the decisions below are proposals
to settle before work begins.

## Why a new repository

- **The port stays a port.** `freecol-ios` is a faithful Swift FreeCol,
  checked against Java recordings. Once the rules change on purpose, Java
  can no longer be the measure of "correct" for the new game. Keeping the
  two apart lets the port go on matching Java (bug fixes, the remaining
  Phase 6 items), while the new game changes freely.
- **History:** start the new repository from the port's history, with
  all of `freecol-ios` (Swift code, data, docs and the recordings), not a
  copy without history. Fixes can then move between the two with
  `git cherry-pick`, at least while the shared code is still close.
- **Name:** to be decided. It should not suggest an official FreeCol
  release, or any other existing game. The README keeps the notice that
  this is a conversion by Claude Code, not made or endorsed by the FreeCol
  Team.
- **License:** FreeCol is GPL v2 or later, so the new game must be too. It
  keeps FreeCol's copyright notices and credits, and offers its source
  with every build. This rules out the App Store (as it already does for
  the port), but not the web, outside distribution of the Mac app, or
  sideloading.

## Ground rules for the new game

- **Classic rules keep working.** The new features are a new ruleset
  that extends `freecol`, the way `freecol` extends `classic`, plus
  engine code that runs only when that ruleset turns it on. A game on the
  `classic` or `freecol` rules plays as before, and the Java recordings
  still check it. That keeps the 500-odd existing tests, and the bugs they
  catch, working for the shared code.
- **New rules get their own tests.** There is no Java game to check them
  against. Each new mechanism gets:
  - tests written from its specification;
  - property tests (goods are never created or lost in transit, money
    adds up, a train never runs off its track);
  - recorded games made by the Swift engine itself, checked so that later
    changes show up as differences, as the Java recordings do now.
- **Original design.** The railway and industry features are original
  work in a well-established genre. They borrow no names, text, rules
  tables, scenarios, maps, artwork, music or sound from any commercial
  game. New art and sound are original, or carry a license compatible
  with the GPL and are credited.
- **Saves:** a new game's saves record the ruleset, as now. A save made
  with the new rules needn't open in the port or in Java FreeCol, but
  saves from either should open in the new game.

## Larger and more complex

1. **Speed first.** Ending a turn on a 200×200 map already takes about 14
   seconds, almost all of it in the AI players' turns (Phase 5 step 8 of
   the port plan). Larger maps, more players and more units make this
   worse. Before the game grows, fix it:
   - profile pathfinding and the AI's planning;
   - cache paths and reuse them between turns;
   - run the AI players at the same time where they don't affect each
     other;
   - and, from the port plan, option C: no player copy of the game.
   Target: a turn under 2 seconds at 256×256 on a recent Mac, measured
   against a fixed set of saves.
2. **Bigger maps:** sizes up to 512×512, with map generator options to
   match (continents, more regions, more native nations and Europeans).
   The minimap, the map's zoom range and saving must all keep up. Saves
   should be compressed, and need loading progress.
3. **A longer game:** play goes on past independence into an industrial
   age. New eras unlock buildings, goods and units over time. FreeCol's
   founding fathers and its monarch already work like this, so the eras
   build on them.
4. **A deeper economy:** more goods and production chains, prices in each
   colony set by supply and demand rather than only Europe's market, and
   the colonies trading with one another. This is the base the railways
   need.
5. **The AI must play all of it.** Every new mechanism needs AI code to
   use it, or the computer players fall behind and the game is easy. Plan
   the AI work with each feature, not after.

## Railways and industry

Railways come once the game reaches the industrial era. They are a new
way to move goods over land, and an economy grows up around them.

- **Track:** a new tile improvement beyond roads.
  - It costs money and time to build, more on hills, mountains and forest
    and across rivers (bridges).
  - Pioneers build it, or later a construction crew.
  - It has a direction through each tile, so routes need planning and
    junctions matter.
  - Players may own their own track, or share it for a fee.
- **Stations:** built in colonies, and later at mines, farms and ports
  outside them. A station's size limits how much it handles. A station
  draws the goods of the tiles around it, the way a colony works its
  tiles.
- **Trains:** new units that move only on track.
  - They carry far more than wagon trains, and much faster.
  - Locomotives get better through the eras.
  - They wear out and need upkeep.
- **Routes and timetables:** these build on FreeCol's existing trade
  routes (which already load and unload at stops). New are:
  - the order of cars;
  - priority loads;
  - waiting for a full load;
  - routes between companies' stations.
- **Industry:** factories outside colonies, which buy their inputs and
  sell what they make. Freight and passenger demand comes from that, and
  from the colonies' growth.
- **Money:** a railway company of the player's.
  - Its income and costs are separate from the colony's treasury.
  - It can take loans, and later issue shares.
  - Other companies (the AI) compete for the same traffic.
- **The map and screens:** drawing track and junctions, and trains moving
  along them. A route editor. A view of each station's goods and waiting
  freight. Reports for income, freight carried and track use.

Proposed order, each step a playable game: track and trains with
hand-made routes, then stations drawing goods, then industry and demand,
then the company's money, then competition.

## The web version

The aim is a browser game anyone can play from a link, with nothing to
install.

### Options

- **A. The engine in the browser (WebAssembly).**
  - The Swift engine (`FreeColKit`) is compiled to WebAssembly with the
    Swift SDK for WebAssembly. A web interface in TypeScript draws the map
    on a canvas and calls the engine.
  - A game runs entirely on the player's machine, so the site is static
    files and can be served from GitHub Pages or any static host. Saves
    go in the browser's storage, and can be downloaded.
  - Risks:
    - Foundation's support on WebAssembly;
    - the size of the download (the engine, plus about 215 MB of data,
      mostly images and sound, which need loading as needed and
      compressing);
    - speed: WebAssembly has no threads by default, so the AI's turn
      can't run alongside the interface.
- **B. The engine on a server.**
  - The engine runs as a Swift server on Linux. The browser shows the
    game and sends commands over a WebSocket.
  - Linux has full Foundation, and this is the way to multiplayer.
  - It needs a server that is always up, with costs and running it, and
    it can't be played offline.

**Recommended:** A first, with the engine kept free of anything that
stops B, so multiplayer can come later on the same code.

### Work

1. **Make the engine portable.**
   - Two Apple-only things remain: Foundation's `XMLParser` (in
     `FreeColXML`) and Apple's `Compression` framework (in `ZipArchive`,
     for saved games). Replace them with Swift code of our own: a small
     XML pull parser (the game's XML is simple, and the reader already
     works from a list of tags), and an inflate/deflate in Swift.
   - Build and test FreeColKit on Linux in continuous integration, then
     for WebAssembly.
   - Spike this first, as the biggest unknown.
2. **An API for the interface.** The apps already talk to the engine
   through snapshots and commands (`GameEngine`, `PlayAction`,
   `GameSnapshot`). Make them JSON (Codable) so a TypeScript interface can
   use them, and generate the TypeScript types from the Swift ones.
3. **Draw the map on a canvas.** `FreeColMap`'s `MapScene` already plans
   the drawing as data (images and positions), without UIKit. The web
   interface needs only to draw that plan with the same images. The same
   map recordings check it.
4. **The screens in the browser:**
   - start with the setup screen, map, unit panel, colony, Europe and
     reports;
   - follow the SwiftUI screens one for one;
   - use the same keys as the Mac app;
   - work on touch, so tablets work too.
5. **Data and sound:** compressed images in a texture atlas, loaded as
   needed; sound as AAC or Opus, from the converted files.
6. **Saves and settings:** browser storage, with export and import of
   `.fsg` files, which stay compatible with the apps.
7. **Release:** a static site with its source linked from every page (the
   GPL's offer of source), and a version number and changelog.

### Checking it

- The engine is the same code, checked by the same tests, now also run
  on Linux and WebAssembly.
- The interface is checked in a headless browser: play a fixed game
  through the TypeScript interface, and compare its snapshots and
  commands with the Swift app's for the same moves.

## Proposed order

1. Create the new repository from `freecol-ios`'s history, with its name,
   README and license notices. The port carries on in `freecol-ios`.
2. Make the engine portable: Linux, then WebAssembly. A spike first.
3. The speed work, measured on large maps.
4. The web version of today's game, so it can be shared while the larger
   game is built.
5. The larger game: maps, eras, economy, with the AI for each.
6. Railways and industry, in the order above.

## Decisions to make

- The new repository's name, and whether it starts from all of
  `freecol-ios`'s history.
- Whether the web version is single-player in the browser (A) or hosted
  (B), and where it is hosted.
- How far the new game moves from FreeCol: a FreeCol variant with
  railways, or a new game on FreeCol's engine with its own setting and
  name.
- Art and sound for the new features: who makes them, and their license.
