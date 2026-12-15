# FreeCol → Swift/SwiftUI: phased port plan

The approach: build a Swift engine with no UI first, and check it against
the Java game at every step. Only then put a UI on top. The Java code
serves as the reference for correct behavior throughout.

What comes after the port (a larger game with railways, in a new
repository, and a web version) is planned in `expansion-plan.md`.

## Phase 0: Decisions and comparison tools (before any Swift)

### Decisions to make first

- **License:** FreeCol is GPL v2+, so a port must stay GPL. The App
  Store's terms have long been considered at odds with the GPL. Decide
  early whether this is a personal or sideloaded build, or something to
  publish.  (Settled since: not the App Store.  The Mac app is signed for
  outside it, and a web version is planned; see `expansion-plan.md`.)
- **Scope for version 1:** single-player only, the `classic` and `freecol`
  rulesets, iPad first (the map needs the screen space), iOS 17+, Swift 6.
- **Defer:** multiplayer, the metaserver, mods (other than how the rules
  files inherit from each other), the map editor, debug menus.

### Comparison tools, written in Java inside this repo

- **Spec dumper:** loads `data/rules/freecol/specification.xml` (which
  extends `classic`) and writes every resolved type, modifier, ability and
  option as sorted JSON.
- **Game-state dumper:** loads a save file and writes a canonical JSON
  snapshot (units, tiles, colonies, players, the market).
- **Turn recorder:** runs N turns with a fixed random seed and dumps the
  state after each turn.

These JSON files become the expected results for the Swift tests. The
Swift code is correct when its dumps match the Java ones exactly.

**Exit criteria:** the dump tools run under `ant`, and a set of reference
files is committed (spec dumps plus about 10 save games of different eras
and sizes).

### Status: dump tools implemented

The tools are in `src/net/sf/freecol/tools/dump/`. Every dump is
canonical JSON (sorted keys, fixed indentation, shortest float form), so
the Java and Swift outputs can be compared with a plain `diff`. Each dump
has two parts:

- `xml`: FreeCol's own XML serialization as a tree (`tag`, `attrs`,
  `children`, `text`). This checks loading and save compatibility.
- `derived`: values the rules engine computes, such as resolved abilities
  and modifiers, combat strength, potential production, colony net
  production, market prices and path costs. This checks the logic.

| Tool | ant target | Output |
|---|---|---|
| `SpecDump` | `ant dump-spec [-Drules="classic freecol"]` | `build/dumps/spec/spec-<rules>.json` |
| `GameDump` | `ant dump-game -Dsavegame="a.fsg b.fsg" [-Drules=freecol]` | `build/dumps/games/<name>.json` |
| `TurnRecorder` | `ant record-turns [-Dseed=1 -Dturns=20 -Dsave.every=10]` | `build/dumps/turns-<rules>-seed<n>/turn-NNN.json` and `.fsg` |

Notes:

- `.fsm` map files have no rules of their own, so `GameDump` needs
  `--rules` (or `-Drules`) for them.
- The game UUID is masked in dumps, because Java generates it with
  `UUID.randomUUID()` rather than the game's random number generator.
  With that masked, two recordings with the same seed are byte-identical.
- `TurnRecorder` runs the server's own turn processing (`csNextTurn` and
  `csNewTurn`), but players don't move: the AI runs through connections
  and threads and isn't reproducible yet. So recorded games have no
  colonies. Colony and pathfinding values need real saves from played
  games, dumped with `GameDump`.
- Each turn's JSON is about 2.5 MB for the default 40×100 map, so commit
  a selection rather than every turn.
- **Java bug found by these tools (fixed):** each save/load cycle added
  another copy of `model.ability.dressMissionary` to every `Europe`.
  `Europe.getAbilities()` adds that ability on the fly, `writeChildren`
  saved it, and `readChild` then stored it as a real ability. Now
  `writeChildren` writes only the stored abilities, and `readChild` drops
  stored copies of that ability (marked `@compat 1.1.0`), which cleans up
  older saves. A save now reloads to an identical snapshot. The Swift
  port should match the fixed behavior: never save or store that ability.

## Phase 1: The `common/model` foundation (~67k lines of Java, 124 files)

### 1a. Remove UI dependencies on the Java side first

Twelve model files import Swing, AWT or client classes: `Area`,
`BuildableType`, `BuildingType`, `Europe`, `ModelMessage`, `Map`,
`Nation`, `Player`, `Settlement`, `Specification`, `TradeLocation`,
`UnitType`. Most of it is `java.awt.Color`, `JList`/`ListModel`,
`ImageLibrary` and `panel.Utility`. Moving those uses out first makes the
layer being ported purely about game logic, and it's a worthwhile cleanup
for the Java codebase anyway.

#### Status: done

`common/model` no longer imports anything from `java.awt`, `javax.swing` or
`net.sf.freecol.client`.

| Was in the model | Now |
|---|---|
| `java.awt.Color` in `Nation`, `Player`, `Area`, `Specification` | ARGB `Integer`s in the `Color.getRGB()` form: `Nation.getRGB()/setRGB()`, `Player.getNationRGB()`, `Area.getRGB()`, `Nation.UNKNOWN_NATION_RGB`. The client converts with `ImageLibrary.toColor()` and `getNationColor(Player/Nation)`. |
| `JList`/`ListModel` parameters of `getMinimumIndex`/`getMaximumIndex` in `BuildableType`, `BuildingType`, `UnitType` | Take a `List<BuildableType>`. The rules stay in the model, and `BuildQueuePanel` passes its list contents. |
| `getLocationImageKey()` in `Location`, `Europe`, `Settlement`, `Map` | `ImageLibrary.getLocationKey(Location)` |
| `getNameAsJlabel()` in `TradeLocation`, `Europe` | Built in `TradeRouteInputPanel` |
| `ModelMessage.splitLinks()` (makes Swing buttons) | Private method in `ReportTurnPanel` |

Checks: the full `AllTests` suite passes (430 tests). The Phase 0 dumps
before and after are identical: both specs, 6 recorded turns, and a map,
including nation colors in the saved XML.

Not checked: the Swing client wasn't started, so the changed drawing code
(nation colors on the map, minimap, chat and players table) hasn't been
looked at on screen. Those changes are mechanical conversions.

**UI dependencies outside `common/model`** are still there. They're mostly
for later phases:
- `common/networking`: 50 message classes import client controllers for
  their client-side handlers. Phase 3 replaces this layer.
- `common/resources`, `common/io/sza`, `common/util/ImageUtils`: image,
  font and color loading. Phase 2.
- Small ones that block porting `common/*` in Phase 1:
  `FreeColSavegameFile` (`MapGeneratorOptionsDialog`), `OptionGroup` and
  `ServerPlayer` (`ClientOptions`), `Messages` (`UIManager`),
  `StringUtils` (`FontMetrics`), `Utils` (screen helpers), `FreeColDirectories`
  and `FreeColDataFile` (Swing file chooser classes), `common/debug`.
- In the server: `java.awt.Rectangle` in `SimpleMapGenerator` and
  `ServerRegion`, `BufferedImage` in `FreeColServer`, `Color` in
  `PreGameController`.

**Order-dependence found while checking:** `Modifier.hashCode()` includes
`ModifierType`'s enum hash, which is based on object identity. So the
order of modifiers in the hash sets changes with unrelated code changes
and JVM versions. The dump tools now sort sibling `ability`/`modifier`
elements to make the order reproducible.

**Modifier application order (checked and fixed):**
`FeatureContainer.applyModifiers` sorts with
`Modifier.ascendingModifierIndexComparator`. That already ordered mixed
types at the same index (additive, then multiplicative, then percentage),
then by id and source. But it wasn't a total order. Two modifiers with
the same index, type, id and source but different values were applied in
hash-set order, and float rounding makes that matter: 2 with −60% then
+25% is 0.99999994 (truncates to 0), but in the other order it's 1.0
(truncates to 1). The shipped rules have no such ties (every tie is the
same operation, differing only in scope or duration), so results don't
change. But mods could create them.

The comparator now also orders by value, increment type, increment,
first turn and last turn. Anything still tied applies exactly the same
operation. `ModifierTest.testTiedModifierOrder` covers this. **The Swift
port must use this same order**: index → type (additive, multiplicative,
percentage) → id → source id → value → increment type (none first) →
increment → first turn → last turn (none first), using `Float`
arithmetic.

### 1b. Swift package layout

```
FreeColKit/                 (Swift Package, no UIKit/SwiftUI imports)
  FreeColCore/              model types, Game, Map, Specification
  FreeColIO/                XML reading/writing, .fsg save files
  FreeColI18n/              .properties loader, StringTemplate
  FreeColServer/            (Phase 3)
  FreeColEngine/            (Phase 3) the actor the UI talks to, and snapshots
  FreeColAI/                (Phase 4)
FreeColApp/                 (Phase 5) SwiftUI (map in Canvas; SpriteKit if needed)
```

Keeping the engine in a package lets it build and test on macOS with
`swift test`, with no simulator needed.

#### Status: done

The package is at `swift/FreeColKit/` (Swift 6 language mode, iOS 17+,
macOS 14+). It builds with `swift build` and for the iOS Simulator with
`xcodebuild`. Compared with the layout above:

- **Two extra low-level modules.** In Java, model classes read and write
  their own XML, so the XML layer has to sit *below* the model, not
  beside it:

  ```
  FreeColIO, FreeColI18n      saved games, rules files / translated strings
          \      /
        FreeColCore           model and rules (common/model, common/option)
          /      |
  FreeColXML     |            FreeColXMLReader/Writer equivalents
          \      |
        FreeColUtil           java.util.Random port, Java rounding, helpers
  ```
- `FreeColServer` and `FreeColAI` are added in Phases 3 and 4, not as
  empty targets now.
- Each module has only a placeholder naming its Java source packages
  until its port step.
- No third-party packages. Saved games are zip archives; step 5 added a
  small zip reader (`FreeColIO/ZipArchive`) instead of ZIPFoundation, so
  the package still needs no network fetch.

**Comparison tooling on the Swift side** (`Tests/FreeColTestSupport`):

- `JSONValue`: a JSON parser that keeps `2` and `2.0` apart, which
  Foundation's `JSONSerialization` doesn't.
- `CanonicalJSON` and `JavaNumberFormat`: write the exact format of the
  Java dump tools, including Java's `Double.toString`/`Float.toString`
  layout (`1.0E7`, `9.9E-4`). Checked against values printed by JDK 18.
  Java always prints two significant digits, picking the closest
  two-digit decimal when the shortest form has one. That only matters
  for the smallest subnormals (`4.9E-324`, and `1.4E-45` for
  `Float.MIN_VALUE`, the "unknown" modifier value). Handled since step 2,
  and the code now lives in `FreeColUtil`.
- `ReferenceDumps`: finds the dumps in `$FREECOL_REFERENCE_DIR` or
  `build/dumps`. Tests that need dumps are skipped when there are none.
- `ReferenceDumpRoundTripTests`: every Java dump (2 specs, 11 turns, a
  map, the manifest) comes out **byte-identical** after a Swift parse and
  rewrite. So once the Swift engine produces the same values, a plain
  file comparison is enough to check it.

**Making the dumps:** `swift/scripts/make-reference-dumps.sh` compiles
the Java game with `javac` (no `ant` needed) into `build/dump-classes`
and writes `build/dumps` in about 20 seconds. `SEED`, `TURNS` and `MAPS`
override the defaults.

Also fixed in the dump tools: saving a game made FreeCol create an empty
`freecol/` directory in the current directory, because the user
directories were never set up. The tools now point them at a temporary
directory.

**Running the tests:**

```
sh swift/scripts/make-reference-dumps.sh
cd swift/FreeColKit && swift test
```

To check every bundled map against Java (step 5), not just four:

```
cd swift/FreeColKit && FREECOL_ALL_MAPS=1 swift test -c release
```

### 1c. Key design choices

- **Classes, not structs, for game objects.** The model is a graph full of
  back-pointers (a unit points to its tile, the tile to its colony, the
  colony to its owner). Rule types (`UnitType`, `GoodsType`, …) are
  read-only after loading and can be shared freely.
- **Ownership (decided in step 1):** the same as Java's.
  - The game's registry holds objects **weakly**, as Java's
    `WeakReference` map does.
  - Containment holds them **strongly**: the game owns players and the
    map, a player owns its units and colonies, and so on.
  - Back-references (an object's `game`, and later a unit's owner or
    location) are **weak**, so ARC sees no cycles.
  - An object that nothing contains disappears from the registry right
    away. Java keeps it findable until the garbage collector runs, so game
    logic must never depend on that delay.
  - Rule objects hold their `Specification` strongly, since the
    specification doesn't point back at them through that property.
- **Reproduce Java's numbers exactly**, or the comparison tests will fail
  on tiny differences:
  - Port `java.util.Random` exactly (it's a short, well-documented
    algorithm). Swift's built-in random generators produce different
    sequences.
  - `Math.round` rounds halves upward (−2.5 → −2), while Swift's
    `.rounded()` rounds them away from zero (−2.5 → −3). Write a
    `javaRound()` helper.
  - Keep `float` as `Float`, not `Double`, wherever the modifiers and
    production calculations use it.
  - Integer division, `%` and `Math.floor` behave the same in both
    languages. **`(int)` casts don't:** Java saturates at the type's
    limits and turns NaN into 0, while Swift's `Int32(x)` crashes. Use
    `JavaMath.toInt`/`toLong`.
  - Java's int arithmetic wraps on overflow and Swift's traps. Use
    `&+`, `&-` and `&*` wherever Java code can overflow (hash
    calculations, random number code).
  - Java strings compare, hash and index by UTF-16 code units, and Swift
    by Unicode characters. Use `JavaString` where order or offsets matter.
- **XML parsing:** Foundation's `XMLParser` is a streaming parser like the
  StAX one FreeCol uses now (`FreeColXMLReader`), so the existing
  `readAttributes` / `readChildren` structure translates almost one to one.
  A protocol replaces the inherited `readFromXML` / `toXML` methods.
- **Save files:** `.fsg` files are zip archives containing `savegame.xml`.
  iOS has no zip file API, but Apple's Compression framework does raw
  deflate, so reading needs only a small reader for the zip structure
  (done in step 5). Writing will need a matching writer in step 10.
- **Java streams** (`java.util.stream` and `java.util.function`, used in
  about 80 imports) map well onto Swift's `map`/`filter`/`reduce`. Port
  `common/util/CollectionUtils` as Swift extensions first, because it's
  used everywhere.

### 1d. Port order (each step builds on the ones before it)

1. **Base objects:** `FreeColObject`, `FreeColGameObject`,
   `FreeColSpecObject`, `ObjectWithId`, `Named`, and `common/util` helpers.

   **Status: done.**

   - **`FreeColUtil`:**
     - `JavaRandom`: an exact port of `java.util.Random`, covering the
       methods FreeCol uses (`nextInt`, `nextInt(bound)`, `nextFloat`,
       `nextDouble`, `ints(n, origin, bound)`, `shuffle`). It also reads
       and writes the saved-game random state, which is Java's object
       serialization of the `Random` in hex, so a Swift game can
       continue a Java game's random sequence.
     - `RandomUtils`, with an optional per-generator `trace` that
       produces the same text as Java's FINEST logging, for finding where
       random sequences start to differ.
     - `JavaMath` (`Math.round`, saturating casts) and `JavaString`
       (`hashCode`, `compareTo`, `parseInt` with Unicode digits,
       `startsWith`, `lastPart`, UTF-16 offsets).
     - `JavaNumberFormat`, moved here from the test support.
   - **`FreeColCore`:**
     - `FreeColObject`: identifiers, `compareIds`, class index,
       equality and hashing as in Java, and the specification/game hooks.
     - `FreeColSpecObject`, `FreeColGameObject` (registration, `internId`,
       disposal), and `ObjectWithId`/`Named` as protocols.
     - The registry part of `Game`, and an identity-only `Specification`.
   - **Deferred to the steps that need them:** abilities and modifiers
     (step 2), XML reading and writing, `copyIn`, `getLinkTarget`,
     `checkIntegrity`. Java's `PropertyChangeSupport` is only used by the
     Swing client, so it isn't ported.
   - **Tests check against Java itself.** `tools/dump/JavaCompatOracle`
     writes what the JDK computes into
     `swift/FreeColKit/Tests/JavaOracle/java-compat.json` (about 200 KB,
     kept with the tests so they always run). It covers:
     - `Random` for 7 seeds: every method, 13 bounds, shuffles, a mix of
       calls, and saved state before and after restoring;
     - `Math.round` and casts for over 200 floats and doubles;
     - string hashing, ordering and parsing;
     - the identifier rules and `compareIds` for 18 ids.

     47 Swift tests pass. A deliberately broken version of the `ints`
     algorithm fails them, so they do catch mistakes.

   Found while porting:
   - **`Random.ints()` depends on the JDK version.** JDK 17+ uses a
     different bounded algorithm from JDK 11, and it gives different
     numbers in 21 of the 91 cases tested. The port follows JDK 17+ (the
     oracle came from JDK 18.0.1.1). A Java game run on JDK 11 makes
     different random decisions wherever `RandomUtils.randomInts` is used.
   - **Some shuffles never use the game's random number generator:**
     `EuropeanAIPlayer` (line 2493) and `NameCache` (line 223) call
     `Collections.shuffle(list)` with Java's global generator, so those
     results aren't reproducible in Java either. Fix these in Java before
     comparing AI turns (Phase 4).
   - **Java `HashMap`/`HashSet` iteration order.** Swift's hashing is
     seeded randomly per process, so any ported loop over a hash container
     that consumes random numbers or produces ordered output must get an
     explicit order. `Game.freeColGameObjects` returns identifier order;
     Java's is `HashMap` order.
2. **The modifier system:** `Feature`, `Modifier` (additive,
   multiplicative and percentage, applied in index order), `Ability`,
   `Scope`, `FeatureContainer`. This is small but every production and
   combat calculation depends on it, so test it heavily.

   **Status: done.**

   - **Ported:** `Feature`, `Modifier` (with Java's `toString`, timed
     modifiers and the total application order), `Ability`, `Scope`,
     `FeatureContainer`, and the feature methods on `FreeColObject`. Also:
     - `Turn`, as a value type with an explicit `TurnCalendar` instead of
       Java's static fields;
     - a minimal `FreeColSpecObjectType` holding a feature container;
     - all 80 ability and 41 modifier id constants, generated from the
       Java source (`ADD_TAX_TO_BELLS` becomes `Ability.addTaxToBells`).
   - **Replacing Java reflection:** scopes call methods by name in Java.
     Here an object answers through `scopeType` (Java's `getType()`) and
     `scopeMethodValue(_:)`. Anything not answered behaves as Java does
     when the method is missing: it compares as `"null"`. The modifiers
     in the rules only use `isIndian`, `isWater` and `isForested`, which
     each class answers when it's ported.
   - **Ownership:** a feature holds its `source` weakly, because a
     colony's features often name the colony as their source.
   - **Lookups return a fixed order** (modifiers in application order,
     abilities by id, source and value) rather than Swift's per-run set
     order.
   - **Deferred:** `Feature.isIndependent`, which needs the rule types
     from step 3; XML reading and writing; `copyIn`.
   - **Tests check against Java.** `FeatureOracle` (part of
     `JavaCompatOracle`) records:
     - 400 randomized modifier sets with deliberate ties: result,
       per-turn values, Java's sorted order and `toString`;
     - 150 scopes against 5 targets;
     - 50 feature containers with 80 lookups each (`hasAbility`, counts,
       `apply`);
     - 151 equality pairs, timed modifiers, and three turn calendars.

     The Swift tests also apply each modifier set in shuffled orders.
     64 tests pass, and three deliberately introduced bugs each fail
     hundreds of checks.

   Found while porting:
   - **Equivalent formulas aren't interchangeable.** Writing the
     percentage step as `base * (1 + v/100)` instead of Java's
     `base + base*v/100` is mathematically the same, but its float
     results differ in 347 of the checks. Port arithmetic exactly as
     written.
   - **Two "get all" methods filter differently.** Java's no-argument
     `getModifiers()` returns every modifier unfiltered (`allModifiers`
     here), while `getAbilities()` and `getModifiers(null, …)` filter
     with a null target. So modifiers whose scopes don't match null are
     left out of the latter. Both behaviors are kept.
   - **An empty scope container isn't the same as none.** Java's
     `ScopeContainer.equalScopes` treats a cleared container as different
     from a missing one, which changes feature equality. This is kept.
   - **A commented-out example in the rules uses a method that doesn't
     exist.** The founding-father scope example in `specification.xml`
     uses `getNationID`, but `Player` has `getNationId`. It's only a
     comment now, but copying it would match nothing.
3. **Rule types:** `FreeColSpecObjectType` and its subclasses `GoodsType`,
   `TileType`, `ResourceType`, `TileImprovementType`, `UnitType`,
   `BuildingType`, `Role`, `NationType`, `Nation`, `FoundingFather`,
   `ProductionType`, `UnitChangeType`, `Disaster`, and so on.

   **Status: done**, with a shifted boundary. Rule types only exist by
   being read from the rules XML, so testing them against Java needed
   XML reading and part of `Specification` now:

   - **Ported:**
     - `FreeColSpecObjectType` in full;
     - `BuildableType`, `GoodsType`, `ResourceType`, `ProductionType`,
       `AbstractGoods`;
     - `TileType`, `TileTypeChange`, `TileImprovementType`;
     - `BuildingType`, `Role`, `UnitType`, `UnitTypeChange`,
       `UnitChangeType`;
     - `NationType`, `EuropeanNationType`, `IndianNationType`,
       `SettlementType`, `PlunderType`, `RandomRange`, `Nation`,
       `FoundingFather`;
     - `Event`, `Limit`, `Operand`, `Disaster`, `Effect`, `AbstractUnit`,
       `TypeCountMap`, `RandomChoice`;
     - every class's XML reading, including the 0.10/0.11 compatibility
       attribute names.
   - **`FreeColXML`:** `FreeColXMLReader`, a pull reader with Java's
     cursor API (`nextTag`, `moreTags`, `closeTag`, typed attributes) over
     a document parsed by `XMLParser`. Attributes follow Java's parsing:
     `Integer.decode` reads `"010"` as 8, and `Float.parseFloat` accepts
     `"1.5f"` and hex floats.
   - **`Specification`:** the type registry with forward declarations,
     the section readers (`TypeReader`), and the ability and modifier
     registries. Also the option-independent part of `clean()` (derived
     lists, experts, nations), and the lookups.
   - **Reading resolved specs:** Swift reads the *resolved*
     specification, the XML Java sends to clients and writes into saved
     games. Option *values* are read for the specification's own
     difficulty level, so `getString`/`getInteger`/`getBoolean` work.
   - **Deferred to the steps with game objects:** methods that need
     `Colony`, `Unit`, `Player`, `Tile`, `Settlement` or `Market`, such as
     `canBeBuiltInColony`, building potential production, limit
     evaluation, plunder and labels.
   - **Tests:** `SpecDump` now also writes the resolved XML. Swift reads
     `classic`, `freecol` and `freecol` at veryHard difficulty, then
     compares every derived value of every type (features, combat
     values, production, upgrades, consumption and more) with Java's.
     They all match, apart from one documented `applyFixes` difference.
     79 tests pass in total.

   Found while porting:
   - **Java `HashMap` order shows up in results**, so `FreeColUtil` now
     has `JavaHashMap`, which reproduces `java.util.HashMap` iteration
     (buckets, resizing, JDK 18 presizing for copies and `putAll`).
     It's checked against Java on 60 maps, where a copy iterates
     differently from its original in 13. Without the hash spreading,
     30 values per spec differ (for example the order of a brave's
     consumed goods). `TypeCountMap`, event limits, starting units, unit
     changes and the type registry all use it.
   - **A Java compatibility fix runs again on every load.**
     `applyFixes` adds a source-less `coastalOnly=false` ability to the
     custom house whenever `hasAbility(coastalOnly)` is false, which is
     always the case when its value is false. A Java client reading the
     resolved XML has the extra ability too (checked), so Swift will
     match once `applyFixes` is ported in step 4. This is recorded as a
     known issue in the test.
   - **Inheritance isn't exercised yet.** The resolved XML has no
     `extends` attributes (Java has already flattened them), so the
     ported inheritance code is first tested in step 4 against the raw
     rules. A deliberately broken inheritance went unnoticed here.
   - **The resolved spec contains every difficulty level's options.**
     Taking the last value found gave the wrong (veryHard) values; now
     only the chosen level counts.
   - **Two Java behaviors that look like bugs, kept as they are:**
     - `Specification.clean()` never clears `buildableUnitTypes`, so
       cleaning twice duplicates the list.
     - `TileTypeChange` reads no id and compares by id, so all changes
       compare equal.
   - **`UnitTypeChange` numbering differs.** Java numbers unnamed
     changes with a process-wide counter; Swift counts per
     specification, so the generated ids can differ when several
     specifications are loaded.
   - **Java's static `Source` objects** are per-specification in Swift,
     since Swift 6 doesn't allow mutable shared statics. Lookups by id
     behave the same.
4. **`Specification` (3.3k lines) and the options in `common/option`:**
   this includes `extends=` inheritance, abstract types and `extends`
   inside type definitions.
   - **Already done in step 3:** the type registry, the section readers,
     and reading resolved specs with option values.
   - **Left for this step:**
     - reading the raw rule set files, with `extends` between rule sets
       (`freecol` extends `classic`) and within types, abstract types,
       `delete` and `preserve`;
     - mods;
     - the option classes;
     - difficulty levels (`prepare`);
     - the compatibility fixes (`applyFixes`);
     - the option-dependent part of `clean()` (turn calendar, ages,
       customs on coast).
   - ✅ **Milestone:** the Swift spec dump matches the Java dump for both
     `classic` and `freecol`, read from the raw rules files.

   **Status: done. Milestone reached**, and extended to a second
   difficulty level and all 15 mods that change the rules.

   - **Options (`FreeColCore/Options.swift`):** `AbstractOption`,
     `OptionGroup`, and the integer, percentage, select, range, boolean,
     string, text, file, unit type, unit and unit list options. Each
     reads its XML and has Java's `toString`.
     - The 21 Java classes become one non-generic hierarchy, since
       Java's `Option<T>` doesn't map onto Swift subclassing.
     - Not ported: the client-only options (audio mixer, language, mod
       list), and merging option groups, which comes with game setup.
     - `GameOptions` and `MapGeneratorOptions` ids (143) are generated
       from the Java source.
   - **`Specification` (`Specification+Fixes.swift`):**
     - the option registries and the option reader;
     - `extends` between rule sets, through a `RulesSource`;
     - deleting types, and partial reads (mods use `partial="true"` to
       change single attributes; Java does it by reflection, here each
       class lists the setters Java has);
     - mods (`loadMods`);
     - `prepare` (fixes, advantages, difficulty level);
     - `applyFixes` with all seven fix functions;
     - the rest of `clean()`: option choices, the turn calendar (now held
       per specification instead of in Java's static `Turn` fields), the
       ages and the customs-on-coast rule.
     - `Specification.loadRules` follows `FreeCol.loadSpecification`
       exactly: read, prepare with the file's own difficulty, clean, then
       prepare again with the chosen difficulty (without cleaning again).
   - **`FreeColIO`:** `FreeColDataDirectory` finds rule sets and mods by
     their `mod.xml` ids, and finds compatibility files in `data/base`.
   - **Tests:**
     - The Java dump now includes every option (class plus `toString`),
       every option group (members and flags), the ages, the turn
       calendar and the difficulty level. `SpecDump` takes `--mods`.
     - Swift loads `classic`, `freecol` (medium and veryHard) and
       `freecol` with each of the 15 mods straight from `data/`, and every
       value matches Java.
     - Reading the resolved XML now matches too. The custom house
       difference from step 3 is gone now that the fixes run.
     - 82 tests pass, with no known issues.
     - Deliberately broken unit type inheritance, rule set `extends` and
       difficulty application each fail 17–18 checks.

   Found while porting:
   - **Most compatibility fixes are no-ops on the current rules.** For
     example, the rules already contain the cargo penalty modifier, so
     removing that fix changes nothing. The fixes get real coverage when
     saved games from old versions are ported (step 10).
   - **Every difficulty level registers the same option ids.** Until
     `prepare` applies the chosen level, the last level read wins. So
     `clean()` (run before the second `prepare`) sees those values; it
     only reads game options, so this doesn't matter today.
   - **The `testing` rule set has no `mod.xml`,** so Java's rules loader
     ignores it; only Java's unit tests use it, by path. It also isn't
     loadable here.
   - **A Java quirk mirrored as-is:** `customsOnCoast` changes an
     ability's value while it sits in a hash set whose hash includes the
     value, so lookups of that ability can miss afterwards. Iteration
     still works.
   - **The oracle files kept with the tests are now 8.2 MB:** the library
     oracle, three resolved specs and 15 mod dumps.
5. **Map and game structure:** `Game`, `Map` (2.9k lines), `Tile`,
   `Region`, `TileImprovement`, `TileItemContainer`, `LostCityRumour`.

   **Status: done.** The bundled maps and a recorded game load in Swift,
   and every map, tile and region value Java computes from them matches.

   - **Ported (`FreeColCore`):**
     - `Map` with `Position`, `Layer` and the spiral `CircleIterator`;
       geometry (distance, direction, rough direction, neighbours, sub
       maps, closest and random land tiles, shuffles); regions;
       latitudes; `resetContiguity`, `resetHighSeasCount`,
       `resetHighSeas`, `resetLayers`, `fixupRegions`,
       `collectStartingTiles`, `importTile`.
     - `Tile`: items, rivers and roads, geography (shore, landlocked,
       polar, river corners, good hill, mountain and river tiles),
       defence, work amounts and allowed improvements, disasters, and
       production: `potentialProduction`, `maximumPotential`, the
       sorted potentials and the best food.
     - `TileItem`, `TileItemContainer`, `TileImprovement` (with
       `TileImprovementStyle` as a value type, and the river and road
       connection updates), `Resource`, `LostCityRumour`, `Region`,
       `Direction`.
     - `TileProductionCalculator`, `WorkerAssignment`, `ProductionInfo`
       and the tile part of `ProductionUtils`.
     - `Game`: players, the map, turn, Spanish succession, UUID, the
       cities of Cibola, and the specification saved in a game.
     - Reading references the way Java's reader does
       (`GameObjectReading.swift`): `lookup`, `findFreeColGameObject`,
       `makeFreeColObject`, `readFreeColObject` and
       `getLocationAttribute`, with a `GameObjectReadable` protocol in
       place of Java's reflective `newInstance`.
     - `Player`, `Settlement`, `Colony` and `IndianSettlement` are stubs
       holding only what tiles refer to (identity, name, owner, tile).
       Their contents are skipped when reading, until steps 7 and 8.
   - **Ported (`FreeColIO`):** `ZipArchive` (stored and deflated entries,
     CRC checked) and `FreeColSavegameFile`, with `readGame` following
     `FreeColServer.readGame`: version check, the server random state,
     the game, and skipping the AI.
   - **Not yet ported**, listed in each class's header comment: units on
     tiles and everything that needs them; players' cached tiles (skipped
     when reading); path finding (step 9); the `Location` interface (step
     6); writing XML; `copyIn` and `checkIntegrity`; labels.
   - **Ownership:** the game holds its players and map, the map its tiles
     and regions, a tile its item container and settlement, a region its
     children. Owners, owning settlements, regions on tiles, parent
     regions and items' tiles are weak. Objects created because something
     referred to them before they were read (a tile naming a settlement
     defined later) are kept alive by the reader until reading ends, as
     Java's references keep them. A test checks that dropping the game
     frees everything.
   - **Tests:**
     - New Java tool `MapOracle` records, for each game: the players, the
       map and its regions, about 40 values for every tile, geometry
       queries around 17 sample tiles, seeded random queries, and the
       results of recomputing contiguity, high seas counts, layers and
       high seas placement. The high seas are then placed a second time,
       far from land, so the code marking edge ocean as leading to Europe
       runs, and each limited resource's bonus is also recorded with one
       unit left, so its quantity limit applies.
     - Inputs: the 23 maps in `data/maps` (read from there) and a game
       recorded by `TurnRecorder` (`Tests/JavaOracle/games`, 75 KB,
       written only if missing so it never changes).
     - Full dumps for a small map and the recorded game are zipped in
       `Tests/JavaOracle/maps/full.zip` (287 KB) and compared value by
       value. Every map has a SHA-256 of its dump in `maps/digests.json`,
       and Swift computes the same document and hash.
     - A debug build takes 10–15 seconds per map, so `swift test` checks
       the two full dumps and two more maps by digest. All 24 inputs are
       checked with `FREECOL_ALL_MAPS=1 swift test -c release`, in under
       2 minutes (Java's `MapOracle` takes 1).
     - All values match Java for all 24 inputs. The map oracle
       regenerates byte for byte.
     - 92 tests passed (36 seconds) at the end of step 5, and the
       package built for the iOS Simulator.
     - Deliberate bugs: ignoring an improvement's magnitude fails 431
       checks per input, not marking edge ocean for Europe 1,673 and
       2,234, and ignoring a resource's quantity limit 8 and 17. The last
       two went unnoticed until the oracle gained the extra checks above.
       Swapping two steps of the spiral iterator makes it never end, so
       the tests hang instead of failing.

   Found while porting:
   - **A bug from step 3:** `TileType` didn't answer the `isWater` and
     `isForested` methods that scopes name, so no improvement was
     allowed on any tile type. The spec tests didn't use those scopes.
     The map tests found it at once: Swift allowed no roads, plowing or
     rivers anywhere.
   - **Ties in sorted potential** are broken by goods type order, through
     Java's `descendingAmountComparator`.
   - **Java reads saved games as server classes.** `ServerRegion` prints
     its size and bounds in `toString`, and class names gain "Server", so
     the oracle avoids both.
   - **`JavaHashMap` lookups were slow:** each one computed Java's string
     hash by walking UTF-16. It now keeps a native dictionary for lookups
     and Java's table only for iteration order; the map tests got 40%
     faster.
   - **A Java quirk mirrored as-is:** `resetContiguity` numbers the land
     masses from 0 again after the water masses, because Java passes the
     counter by value. So the first land mass and the first ocean share
     number 0, and `isConnectedTo` says a land tile and a water tile are
     connected when their numbers match. Path finding uses contiguity to
     decide whether a path can avoid a carrier, so this may matter in
     step 9.
6. **Locations and containers:** `Location`, `UnitLocation`,
   `GoodsContainer`, `Goods`, `AbstractGoods`.

   **Status: done.** The units in the bundled maps and the recorded game
   are read where Java reads them (tiles, carriers, native settlements,
   Europe, the high seas), and everything Java computes about them,
   their locations and their goods matches.

   - **Ported (`FreeColCore`):**
     - The `Location`, `Locatable` and `Ownable` protocols, and
       `NoAddReason`.
     - `UnitLocation` and `GoodsLocation`. `Tile` is now a
       `UnitLocation`; `Settlement` and `Unit` are `GoodsLocation`s.
       `Map` is a `Location`, and tile items are `Locatable`.
     - `GoodsContainer` (in Java's `HashMap` order, with save, restore,
       remove above, moving goods) and `Goods`. `AbstractGoods` was
       already done apart from labels and `evaluateFor`, which need
       i18n and markets.
     - `HighSeas` in full.
     - **The first part of `Unit`:** everything it reads from a save,
       its abilities and modifiers (type, role, owner, location), and what
       it does as a location and as cargo: space, holds, what it can
       carry or be added to, where it is (`up`, rank, carrier, Europe).
       The rest of `Unit` is step 7.
     - **Stand-ins that grew:** `Player` now reads its nation type,
       founding fathers, own abilities and modifiers, Europe and high
       seas. `Europe` reads its units and features (including the
       dress-missionary ability Java always adds). `Settlement` reads its
       units and goods, and has Java's rank, `up` and add rules.
   - **Simplified until step 7:** Java's `setState` and `setLocation`
     have side effects (moves, work, colony updates). For now, adding a
     unit to a ship or a tile sets its state directly, and `setLocation`
     only moves the unit between locations. Both are marked in the code.
   - **Ownership:** a location holds its units, a goods location its
     container, a player its Europe and high seas. A unit's location,
     owner, destination, entry location, teacher, student and home
     settlement are weak, as are a container's parent, goods' location
     and the high seas' destinations. A test checks that dropping the
     game frees units, containers, Europe and the high seas.
   - **Tests:**
     - `MapOracle` gained three sections: every unit (about 40 values
       each), every unit location (contents, capacity, what can be added:
       the units nearby, a unit of another player, goods of each type in
       four amounts), and every goods container, including a fixed
       sequence of changes to each. Players now include their features.
       To reach code the data doesn't, each ship also records its loads
       with a part-filled hold.
     - All values match Java for all 24 inputs. The full dumps are now
       340 KB zipped.
     - New `LocationTests` check that units are where they say, goods
       know their locations, goods move between holds, cargo space adds
       up, and the game owns everything.
     - 97 tests pass in 49 seconds; all 24 maps take 3 minutes in a
       release build; the package builds for the iOS Simulator.
     - Deliberate bugs: not counting part-filled holds fails 322 and 224
       checks, a wrong goods hash order 1,123 and 741, ignoring
       part-filled holds when loading 242 and 178, dropping the enemy
       occupation test 40 and 5, ignoring the owner's abilities 242 and
       187. The last three went unnoticed until the oracle gained the
       extra checks above.

   Found while porting:
   - **Java's `GoodsContainer.toString` cuts two characters when there are
     no goods**, so an empty container prints as `[goodsContainer:5371]]`.
     Mirrored, as the oracle records it.
   - **Sorting the game's object registry was slow**, as each comparison
     split both identifiers again. Working out the parts once per object
     halved the time of the detailed map tests.
   - **Java's `readList` returns without closing the element when the
     length attribute is missing**, which would confuse the rest of the
     read. FreeCol always writes the length, so the Swift version simply
     closes the element.
7. **Units and settlements:** `Unit` (5k lines), `Settlement`, `Colony`
   (3.3k), `Building`, `ColonyTile`, `WorkLocation`, `IndianSettlement`.

   **Status: done.** Colonies and native settlements are read in full,
   and what Java computes about them (production, consumption, build
   queues, education, export data, native prices and wanted goods) and
   about every unit's rules and moves matches.

   - **Ported (`FreeColCore`):**
     - `Settlement` in full: type, owned tiles, features, radius and
       line of sight, port connections, consumption, what it can
       provide.
     - `WorkLocation`, `Building` and `ColonyTile`, with occupations,
       suggestions and production. `BuildingProductionCalculator`,
       `ProductionMap`, `ProductionCache`, `BuildQueue`, `ExportData` and
       the `Consumer` protocol (`ColonyProduction.swift`).
     - `Colony` in full apart from what needs the server or messages:
       production and its cache, net production, sons of liberty and
       Tories, build queues and what can be built (with `Limit`
       evaluation), education, warehouses, food and horses, unit
       joining and leaving, the rules for claiming and abandoning.
     - `IndianSettlement` in full: contact levels, alarm and `Tension`,
       missionaries, owned units, prices, wanted goods, gifts, trade
       amounts.
     - **The rest of `Unit` (`UnitRules.swift`):** `setState` and
       `setLocation` with Java's side effects, work types and
       production, type and owner changes, roles (military, automatic,
       captured equipment), experience and teaching, unit changes,
       moves left, and `MoveType` with every naval, land, trade,
       learning and missionary rule and the move cost. Also line of
       sight, attack and ambush tests, treasure, and the AI's pioneer and
       scout scores.
     - **`Player` grew** gold, liberty and immigration, units and
       settlements, stances and tensions, land prices and claim rules,
       mission bans, the entry tile, and the scope methods rules ask
       about.
   - **Simplified until later steps:** trade routes (step 8), so
     `couldMove` never sees one; anything that sends messages or needs
     the server (Phase 3); telling the AI about an owner change (Phase
     4).
   - **Java recomputes production types when reading**, through
     `Unit.readAttributes` and `Game.readChildren`. Swift does the same,
     or work locations would show different production.
   - **Tests:**
     - None of the earlier inputs had a colony, so a new Java tool,
       `ColonyGameMaker`, makes one game, kept in `Tests/JavaOracle/games`
       (88 KB). It generates a game from a fixed seed, founds three
       colonies (1, 4 and 8 colonists of varied types) for each European
       player, adds schools, build queues, a missionary, a soldier and
       pioneers, and plays 3 server turns.
     - `MapOracle` gained sections for colonies (every work location
       with its production, every value of the colony's own), native
       settlements, and the rules of every unit: about 30 values, its
       move type and cost to each neighbour, and its move type to every
       settlement and every unit on the map, from its own tile and from
       the water next to the target.
     - A last section sets peace and contact between everyone (with two
       Europeans at war) and loads one ship. Without it, scouting,
       learning, missions and trade were never reached, as no one had
       met the natives.
     - All values match Java for all 25 inputs. The full dumps are now
       716 KB zipped.
     - 97 tests pass in 85 seconds; all 25 inputs take 4 minutes in a
       release build; the package builds for the iOS Simulator.
     - Deliberate bugs: the rounding of part moves fails on all three
       detailed inputs, and dropping the war check on trade fails on the
       colony game. Dropping a tile's sight bonus goes unnoticed, because
       no tile type in the bundled rules has one (only the scout role and
       de Soto do).
8. **Players and economy:** `Player` (4.6k), `Europe`, `Market`,
   `Monarch`, `HighSeas`, `TradeRoute`, `NativeTrade`.

   **Status: done.** Every part of a saved player is read (apart from
   messages and history), and what Java computes about players, their
   markets, monarchs, Europe and trade matches.

   - **Ported (`FreeColCore`, about 4,000 lines):**
     - `Player` in full (`Player.swift`, `PlayerRules.swift`): state
       and reading; units in Java's `HashSet` order; the next-unit
       iterators (`UnitIterator`); migration, liberty, founding
       fathers and the Thomas Paine bells bonus; taxes, boycotts and
       trade; prices in Europe; trade routes; settlements; stances,
       tension and contact; claims; and the AI's colony site values.
     - `Market`, `MarketData` and `LastSale`.
     - `Monarch` with its actions, taxes, REF growth, support and
       mercenaries, and `Force`.
     - `Europe` in full: recruits, unit prices, recruit price,
       immigration, goods prices and trade.
     - `TradeRoute`, `TradeRouteStop` and the `TradeLocation` protocol
       (colonies, native settlements, Europe). Units follow routes and
       stops.
     - `NativeTrade`, `NativeTradeItem`, `GoodsTradeItem` and
       `TradeItem`.
     - Game setup: `NationOptions` and the map editor's `Area`s.
     - **Left from earlier steps:** pricing and equipping at a location
       (`priceGoods`, `equipForRole`); `evaluateFor` for goods, units,
       work locations and colonies; build prices; and tile potential
       ordered by market price (`Valuation.swift`).
   - **Not yet ported:**
     - Strength (`calculateStrength`, the monarch's war support) needs
       the combat model (step 9).
     - Messages, history and election turns (step 10).
     - Names (`NameCache`) and labels.
     - The diplomatic trade items (colonies, gold, stances, units,
       incitement) come with diplomacy in Phase 3.
     - Players' views of tiles (`cachedTile`) and visibility (`canSee`,
       `getVisibleTileSet`) are server state: Java keeps cached tiles
       only in a server game, and the server overrides `hasExplored`.
       They move to Phase 3 and are still skipped when reading.
   - **Java behaviour mirrored:**
     - **The unit set:** `getUnitSet` copies the `HashSet`, which can
       reorder it, so Swift returns the units in the copy's order. Unit
       hashes are Java's (`31 × id hash + game id hash`).
     - **`DoubleStream.sum`:** compensated (Kahan) summation, as Java
       uses for strengths.
     - **Shared AbstractUnits:** the rules' unit lists are handed out
       uncopied, so forces built from them (mercenaries) change the
       rules' own numbers. Swift's `AbstractUnit` is a class, so it does
       the same.
     - **`maxBy`/`minBy`:** keep the first of equal values.
     - **Int wraparound:** an undefined mercenary price times two units
       is 0.
     - **Rounding:** `amount × weight` is float arithmetic, and
       products are rounded left to right (`v × 0.67 × development`).
   - **Not compiled in Java:** `getOutpostValue` sits inside a comment
     whose javadoc is never closed, so it isn't part of FreeCol and
     isn't ported. The compiled class (`javap`) is the list of what
     exists.
   - **Tests:**
     - A new Java tool, `EconomyGameMaker`, loads the colony game and
       adds what only comes later in a game: trade routes with ships
       following them, last sales, offered and current fathers, a
       raised unit price, trade and a boycott, Thomas Paine and a tax,
       gold, a privateer attack and a mission ban. It moves the turn to
       60, when the monarch starts to act. The result is kept with the
       tests (89 KB) as a fourth detailed input.
     - `MapOracle` gained three sections:
       - **players:** about 40 values each, including the unit set's
         order, the next active units, trade, prices, relations, ports,
         claimable tiles, the colony site value of every third land
         tile, Europe, the market data and its order, the monarch's
         forces, actions, choices, taxes and seeded random offers, and
         the tax limits.
       - **setup:** the nation options and areas.
       - **economy** (after everyone has met): trading in every market
         and raising the tax; a trade route made, verified, followed and
         removed for each European; and a native trade session between
         a loaded ship and every native settlement.
       Colonies, work locations and units also record their values and
       routes.
     - All values match Java for all 26 inputs. The full dumps are now
       1.2 MB zipped.
     - 97 tests pass in 2 minutes. All 26 inputs take under 4 minutes
       in a release build. The package builds for the iOS Simulator.
     - **Deliberate bugs:**
       - dropping the price limit on New World goods fails 32 checks on
         each saved game;
       - using the unit set without the copy's reordering fails 9 or 10
         per input;
       - a bells bonus ignoring the tax fails on the economy game.
       Changing the monarch's lower-tax threshold was missed until the
       oracle gained the tax limit checks; now it fails 3.
9. **Combat and pathfinding:** `SimpleCombatModel`, `PathNode`,
   `CostDecider`, the A\* search in `Map`, `GoalDecider`.

   **Status: done.** Combat odds, powers, modifiers and results, and
   every path and search the oracle asks for, match Java.

   - **Ported (`FreeColCore`, about 2,800 lines):**
     - **Combat (`CombatModel.swift`):** `CombatModel`,
       `SimpleCombatModel` (offence and defence power, offensive and
       defensive modifiers for land, naval, settlement and bombard
       combat, and attack results with `resolveAttack`), and
       `HitpointsCombatModel`, which only the `hitpoints` mod uses.
     - **Path finding (`Pathfinding.swift`, `MapSearch.swift`):**
       - `PathNode`;
       - the cost deciders (base, tile cost, legal tiles, avoiding
         settlements, blocking units and naval danger, and composed);
       - the goal deciders, including `MultipleAdjacentDecider`;
       - the A\* `searchMap`, `findPath` (Europe and tiles, with or
         without a carrier), `search`, `searchCircle` and the best entry
         tile.
     - **Unit (`UnitPaths.swift`):** paths and turns to reach;
       - the nearest settlement, port and intermediate port;
       - the trivial path and the path start;
       - resolving a destination at sea, the repair location;
       - searching for danger;
       - combat modifiers and ranged attacks.
     - **Left from earlier steps (`Defence.swift`):**
       - the defending unit of tiles, colonies and native settlements;
       - colony defence power, ratio and how well defended;
       - plunder ranges and amounts;
       - tile safety (dangerous to ships, safest and safe tiles,
         blocked);
       - player strength and the REF strength ratio;
       - the monarch's war support;
       - players' visibility (`canSee`, cached until invalidated as in
         Java, `getVisibleTileSet`, `canSeeUnit`).
     - **Explored tiles:** Java's server keeps each player's cached
       copy of each tile. Swift now records which players have one
       (`Tile.isExploredBy`), which the high seas search and visibility
       need. The copies themselves are still skipped (Phase 3).
   - **Not yet ported:**
     - `serverAvoidIllegal` and the stealthy goal decider (server and
       AI, Phases 3 and 4);
     - search tracing.
   - **Java behaviour mirrored:**
     - **Java's `PriorityQueue`:** the binary heap is ported exactly
       (offer, poll, removal from the middle), as it decides between
       equal-cost nodes and so which path is found.
     - **Modifier indexes changed in place:**
       - `getCombatModifiers` gives the unit type's, owner's and role's
         modifiers their combat indexes;
       - the compatibility fix gives default-index modifiers the general
         index;
       - both change the rules' own modifiers, and the shared "unknown
         defence" modifier.
     - **The composed cost decider** never resets its highest cost.
     - **Tiles have no modifiers of their own**, so the ambush bonus
       adds nothing.
     - **Nation types** now answer the `isIndian`, `isEuropean` and
       `isREF` scope methods. Without them, the Cortes-style offence
       bonus against natives never applied.
   - **Path nodes:** the link back is weak, as two strong links would
     never be freed. A path is held by its first node, and a search
     keeps every node it makes until it ends, so replaced nodes still
     link back as in Java.
   - **Speed:** in a release build, Swift's searches are now within
     about 2× of Java. The changes:
     - the search keys its maps by object rather than string id;
     - feature lookups no longer rebuild sets (closer to Java too);
     - lookups by id alone are memoised until the features change;
     - `initialMovesLeft` is cached for the length of a search.
   - **Tests:**
     - `MapOracle` gained four sections:
       - **paths:** about 15 per European unit: to each colony, Europe
         and the entry tile; carried, and from aboard a ship; nearest
         settlement and port; the trivial and intermediate paths;
         repair; entry tiles; danger. Also paths for some native units,
         and tile searches for every input.
       - **combat:** each unit's measured offence and defence; attacks
         within three tiles with odds, powers, modifiers and seeded
         results from both models; bombardment; duels between one unit
         of each owner, type and role and every foreign one; colony and
         settlement defence and plunder; player strength, war support
         and tile safety.
       - **visibility:** explored and visible tiles, and what each
         player can see.
     - The economy game now also has a drydock in one colony and a
       colonist aboard a ship, so repairs and carried paths are
       reached.
     - All values match Java for all 26 inputs. The full dumps are
       1.2 MB zipped.
     - 97 tests pass in 4.5 minutes in a debug build (the detailed
       comparison takes 3.5 of them). All 26 inputs take 5.5 minutes in
       a release build. The package builds for the iOS Simulator.
     - **Deliberate bugs:**
       - Java's heap tie order: fails 512 checks.
       - Dropping the land attack bonus: fails 1,971.
       - Ignoring repair colonies: missed until the drydock was added;
         now fails.
       - Two can't be reached by any save:
         - the extra cost of unexplored tiles: a server game's tiles are
           all explored, so only client paths use it;
         - the turn spent disembarking before walking inland: every
           colony is coastal, so carried units sail into them.
     - The duels reach captured colonies, damaged ships, promotions,
       evasions and lost or captured equipment. Natives rarely win, so
       pillage, demotion and destroyed settlements are not reached.
10. **`StringTemplate`, `ModelMessage`, and the `.properties` loader:**
    Java's escaping rules plus FreeCol's `{{plural:…}}` and `{{tag:…}}`
    syntax.

    **Status: done.** Every message in all 60 bundled languages, every
    template rendered with sample numbers, and the labels, history and
    messages of a saved game match Java.

    - **Ported (`FreeColCore`, about 2,300 lines):**
      - **The loader** (`MessageBundle`). FreeCol's message files are
        not `java.util.Properties`; Java reads them line by line:
        - a line starting with `#` is a comment;
        - the key is the trimmed text before the first `=`, and the
          value the trimmed rest;
        - `\n` and `\t` are the only escapes;
        - lines end at `\n`, `\r` or `\r\n`, and nothing continues a
          line.
        Files load in Java's order: the default, the language, the
        country and the variant, from `data/strings`, then from each
        rule set with a mod descriptor and specification (classic,
        freecol).
      - **`Messages`:**
        - `message` for keys and the four template types;
        - Java's `replaceChoices` and `getChoice`, ported on UTF-16 code
          units so indexes and substrings behave as in Java;
        - the key helpers;
        - `getUnitLabel`;
        - the season names, from NameCache.
      - **Plural rules (`NumberRules.swift`):** the CLDR data, `Rule`
        and `Relation` (`is`, `in`, `within`, `mod`, `not`), the simple
        rule classes, and Java's `Double.parseDouble` for selectors.
      - **`StringTemplate`, `ModelMessage` and `HistoryEvent`:** with
        reading, Java's `toString` and `hashCode` (the message's text
        includes it), and the @compat 0.11 forms.
      - **Labels (`Labels.swift`):** about 60 label methods, covering
        units (plain, national and full), players, tiles, regions,
        settlements, work locations, goods, abstract units, turns,
        trade routes, location labels (also as a player sees them),
        and combat odds.
      - **Player:** history and messages are now read (they were skipped
        before), with election turns, the start game, emigration and
        price change messages.
    - **Not yet ported:**
      - NameCache's name generation (settlements, regions, ships,
        mercenary leaders), which the server uses (Phase 3).
      - Mod message files, and the client's message filtering by
        option (Phase 5).
    - **Java behaviour mirrored:**
      - **French has no plurals in FreeCol:** its CLDR rule ("n within
        0..2 and n is not 2") is neither of the two simple forms Java
        recognises, so Java stores nothing for it.
      - **`Rule.toString`** runs "or" conditions together. Only single
        conditions are ever compared, but it is mirrored.
      - **Season names are cached** from the first language that asks
        for them. Java then shows English seasons in Russian if English
        was loaded first.
      - **`StringTemplate.copy` shares the list of pairs** with the
        original.
      - **A template's `toString`** runs its pairs together with no
        separator.
    - **Tests:**
      - A new Java tool, `I18nOracle`, records for each language:
        - its loaded messages;
        - each key's message;
        - each key with placeholders or choices rendered as a template,
          with every placeholder set to 0, 1, 2, 5 and 21 (this reaches
          the plural and tag choices);
        - the plural category of 39 selectors, including Java's odd
          number forms (`+3`, ` 4 `, `1e1`, `3f`, `NaN`).
        It also records the economy game's labels, history and
        messages, with their Java forms and hashes, in 7 languages.
      - Full documents for English, German, Russian and Polish are
        zipped in `Tests/JavaOracle/i18n/full.zip` (1.1 MB). All 60
        languages have digests.
      - By default the tests check the four in full, 12 more by digest
        and the labels. `FREECOL_ALL_MAPS=1` checks every language.
      - The economy game now also has history, messages and a named
        missionary.
      - 103 tests in 24 suites pass in about 3.7 minutes in debug.
        In release, all 26 map inputs and all 60 languages take about
        5 minutes. The package builds for the iOS Simulator.
      - **Deliberate bugs:**
        - Bracket matching off by one: the renderer crashes.
        - Dropping the tab escape: 21 differences in each full
          language.
        - Dropping the plural rules' integer check: 1.
        - The message hash without the displayed flag: 28.
        - A wrong separator in named unit labels: missed until the
          economy game got a named unit with a role; now 21.
    - ✅ **Milestone:** loading any of the 10 reference saves in Swift
      produces the same snapshot as Java. Saving it and loading it again in
      Swift also gives an identical snapshot.

### 1e. Tests

- There are 42 model tests in `test/src/net/sf/freecol/common/model/`,
  including `ColonyProductionTest`, `CombatTest`, `ModifierTest`,
  `PathfindingTest` and `SerializationTest`. Port them to Swift Testing
  alongside each step above. Some depend on server-side helper classes,
  so expect a few of them to wait until Phase 3.
- Every reference save becomes a comparison test, and the turn recordings
  get used in Phase 3.

**Status: done.** All 42 test files are ported, one Swift file per Java
file, in a new `FreeColModelTests` target: 271 Swift tests for Java's
272 (MarketTest's two empty tests are left out, and RandomRangeTest's
checks for bad arguments became two exit tests). 254 run and pass; 17
wait for later phases, and one check that fails in Java too is a known
issue.

- **Building games in code.** The Java tests build their games with the
  server's constructors (`ServerGame`, `ServerPlayer`, `ServerUnit`,
  `ServerColony`, `ServerBuilding`, `ServerIndianSettlement`), while the
  Swift model could only be read from saves. The model side of those
  constructors is now in `FreeColCore`, ready for the server in Phase 3:
  - `Player(game:nation:)`: Europe, the high seas, the monarch, the
    market and the nation type's features;
  - `Unit(game:location:owner:type:role:)`: creation changes,
    nationality, role, location and owner;
  - `Colony(game:owner:name:tile:)`: colony tiles, the free buildings
    and the default queues; `Building` and `ColonyTile` initializers;
  - `IndianSettlement(game:owner:name:tile:isCapital:learnableSkill:missionary:)`;
  - `Settlement.placeSettlement`, `exciseSettlement` and `changeOwner`,
    and `Tile.changeOwnership` and `changeOwningSettlement`;
  - `Game.addPlayer` (which now takes the nation out of the nation
    options, as in Java), `changeMap`, `canAddNewPlayer` and
    `sortPlayers`;
  - disposal of units and settlements (Java's `getDisposables` and
    `disposeResources`).
- **Also ported, because tests use them:**
  `BuildingType.potentialProduction`, `WorkLocation.setWorkFor`,
  `Settlement.canImproveUnitMilitaryRole`,
  `IndianSettlement.tradeGoodsWithSettlement`, `Role.availableRoles`,
  `FoundingFather.isAvailableTo`, the specification's option setters
  and `applyDifficultyLevel(id)`, `removeScope` and `copyScopes` on
  types, unit type changes made in code, and
  `Specification(resolved:source:)` for documents that extend a rule
  set.
- **Fixes found on the way:**
  - `Tile.changeType` did not update the colony working the tile.
  - Scopes asked players for `getNationID` rather than Java's
    `getNationId` (only an XML comment in the rules uses the wrong
    name, so no game was affected).
  - Unit types did not answer scope methods such as `getLineOfSight`,
    which Java finds by reflection.
- **The test helpers** (`FreeColTestCase.swift`) mirror Java's
  `getStandardGame`, `getTestMap`, `getCoastTestMap`,
  `getStandardColony`, `MapBuilder`, `ColonyBuilder` and
  `IndianSettlementBuilder`. Java shares one specification between all
  tests; here each suite loads its own and runs its tests in turn, as
  suites run in parallel. Game objects refer to their game weakly, so
  the helpers keep every test game alive; otherwise a test that only
  holds a map or colony loses the game (at once in an optimized build).
- **Running the Java tests** shows what Java itself does. Java's
  `AllTests` passes 268 tests but leaves out `PathfindingTest`, which
  fails in Java: its last check expects a colony where Java (and Swift,
  on the same tile) finds the native settlement. That check is a known
  issue here.
- **Waiting for later phases (disabled, with the reason):**
  - writing XML: `SerializationTest` (also needs an XML Schema
    validator), `MonarchTest.serialize`, `BuildingTest.serialize`, and
    the copies that go through XML (`copyColony`, `Unit.copy`,
    `Map.copy`, `Tile.copy`);
  - the server (Phase 3): `CombatTest.regulars` and `captureConvert`
    (`csCombat`), `IndividualFatherTest.deLasCasas`
    (`csAddFoundingFather`), `HighScoreTest`.
- **Differences in form only:**
  - Java's `equals` and `hashCode` on templates are `javaEquals` and
    `javaHash`.
  - Java's exceptions for bad arguments are preconditions here, checked
    with exit tests.
  - Tensions are values, so a change is written back.
  - Some loops over Java's repeated assertions are folded together.
- All 374 tests in 65 suites pass in about 4.6 minutes in debug (the
  model tests alone take 15 seconds), and the package builds for the
  iOS Simulator.
- **Deliberate bugs**, each caught:
  - settlements claiming only their own tile: 6 tests, 102 failures;
  - `Tile.changeType` not updating the colony: 2 tests;
  - unit types not answering `getLineOfSight`: 3 tests;
  - new players without their nation type's features: at least 8
    tests.

**Exit criteria:** the engine loads the rules and real saves, answers the
same questions as Java (production, combat odds, paths, prices), and
passes the ported tests.

## Phase 2: Load the game's data files

- Port `common/resources` and `common/io` with resource mappings (the
  `data/base` `.properties` files) so the engine can find images, sounds
  and fonts.
- Prepare the 215 MB of `data/` for iOS: put images in asset catalogs or
  keep the folder structure, drop the formats iOS can't use, and look at
  shrinking the images.
- Small phase, but the UI depends on it.

**Status: done.** The merged resource mapping in all 61 languages, every
mod's mapping, and Java's decoding of colours, fonts, the animated font,
the animations and properties files match Java. `swift/scripts/prepare-ios-data.sh`
makes an iOS copy of `data/` (160 MB, or 89 MB without the extra image
sizes, from 215 MB).

- **Ported, in a new `FreeColResources` module** (`common/resources`
  and `common/io/sza`):
  - the resource kinds (colour, font, string, animated font, animation,
    sound, video, image), with Java's caching keys and locators;
  - `ResourceFactory`, which picks the kind from the URI and key and
    makes one resource per URI;
  - `ResourceMapping`, with its key prefixes, `resource:` aliases and
    layering;
  - `ResourceManager`: data/base, the total conversion (data/default
    and its parents), mods and the saved game, each replacing keys of
    the ones before;
  - the loader (`FreeColDataFile.getResourceMapping`): the resource
    files for the language, keys ending ".r0", and each image's other
    sizes (`name.size2.png`) and variations (`name1.png`), found by
    listing its directory and sorted as Java sorts paths;
  - Java's `Color` names and hex values, `Font.decode`, `FAFile` (the
    signatures on the declaration of independence),
    `SimpleZippedAnimation` and `PropertyList`.
  - Resources describe and parse but do not decode images or sounds;
    that is for the UI. Animation frames keep their image data, with
    the size read from the PNG or JPEG header.
- **Also ported:** `java.util.Properties.load` (`FreeColUtil/JavaProperties`),
  which the resource files use, unlike the message files: ISO 8859-1,
  `=`, `:` or white space between key and value, continued lines and
  `\u` escapes. `FreeColDataFile` and `JavaURI` (FreeColIO) write file
  URIs as Java's `File.toURI` and `Path.toUri` do, since those are the
  caching keys.
- **Differences:**
  - Java drops sounds it can not decode; here a sound file only has to
    exist.
  - Java fails on an image name without a dot or in a directory it can
    not list, and on a ".r0" alias; here those are skipped. The bundled
    data has none.
  - Zipped data files (Java reads them as jars) are not supported; the
    bundled data and mods are directories.
- **Unicode:** paths are kept as strings, never read back from a `URL`,
  whose path decomposes accented letters. Some string resources hold
  precomposed Greek letters, which only the digests caught: Swift
  strings compare equal under canonical equivalence, but their bytes
  differ.
- **Tests:**
  - A new Java tool, `ResourceOracle`, records the merged mapping of
    each language (every key's kind, caching key, locator, colour, font,
    string, sound files, image sizes and variations), each mod's
    mapping, colour and font names, the animated font's letters and
    names with their points, every animation's frames, and how
    `java.util.Properties` reads eleven tricky documents. English and
    Russian are written in full (zipped, 110 KB), every language as a
    digest.
  - By default six other languages are checked by digest;
    `FREECOL_ALL_MAPS=1` checks all 61 (about a minute).
  - The 15 tests take 10 seconds. All 389 tests in 66 suites pass in
    about 4.4 minutes in debug, and the package builds for the iOS
    Simulator.
  - **Deliberate bugs**, each caught:
    - not dropping a variation's trailing digits: 3 failures;
    - alpha for colours of exactly eight characters: 7;
    - no continued lines in properties files: 2;
    - no `resource:` aliases resolved: 4.
- **Preparing `data/` for iOS** (`swift/scripts/prepare-ios-data.sh`,
  into `build/ios-data`):
  - **Folders, not asset catalogs.** The mappings name files by path,
    variations and sizes are found by listing directories, and mods add
    files of their own; an asset catalog allows none of these.
  - **Sound:** iOS plays neither Ogg Vorbis nor Theora. The 38 Ogg
    sounds become AAC with macOS's `afconvert`, which decodes Vorbis on
    macOS 15: music at 160 kbit/s (it was about 430), other sounds at
    128. Music drops from 86 to 39 MB. The mappings still name the
    `.ogg` files, so caching keys stay Java's; `IOSFormats` makes the
    sound and video resources read the converted files.
  - **Video:** the opening video becomes MPEG-4 if ffmpeg is installed,
    and is left out otherwise (it is here).
  - **Images** stay PNG (87 MB). Of the 97 MB of PNGs, 69 are the
    other sizes Java loads with 2 GB of memory or more. iPhone screens
    probably want them, so they are kept unless `NO_SIZES=1` is given,
    which goes with loading the resources with `highQuality: false`.
    No lossless PNG optimiser is installed; one (such as oxipng) could
    shrink them further.
  - `modsNotWorking`, READMEs and `.DS_Store` files are left out.
  - A test checks the prepared data maps the same keys as `data/`, with
    every sound playable, when it has been made.

## Phase 3: Turn processing without a separate server (~45k lines of server code, without the AI)

- Port `server/model` (`ServerPlayer`, `ServerUnit`, `ServerColony`, …)
  and `server/control` (`InGameController`, `ChangeSet`).
- **Drop the network layer.** FreeCol currently runs its own server even
  in single-player and sends ~19k lines' worth of protocol messages.
  Instead:
  - Player actions become typed Swift commands, such as
    `moveUnit(id, direction)`.
  - `ChangeSet` becomes a list of change events that the UI observes.
  - Keep the boundary between engine and UI strict, so multiplayer could
    be added back later.
- Port `server/generator` (map and game generation).
- Run the engine off the main thread (a Swift `actor`), with the UI
  reading snapshots.
- ✅ **Milestone:** with the same seed, the recorded turns match the Java
  recordings turn by turn, for N turns with only computer-controlled
  players.

### 3a. Size and how it is checked

Without the AI and the networking, the server is about 18,000 lines:
`server/model` (10k, with `ServerPlayer` at 4.7k), `server/control`
(4.3k, nearly all `InGameController`), `server/generator` (3.3k), and
`ChangeSet` (1.6k, in common/networking).

The recorded turns (`TurnRecorder`) are the check. The recorder makes a
seeded game and advances it with the server's own new-turn processing
(`csNextTurn` and `csNewTurn`), without player moves, so it needs no AI.
Each turn is dumped as the saved game's XML tree, and the saves hold the
server's random state. So the Swift engine reads Java's turn N, runs the
same processing with the same random numbers, writes the game as XML,
and must give Java's turn N+1. That needs the model to write XML first.
The milestone's turns with computer players need the AI, so they came
with Phase 4 (step 4 has them: sixty rounds of two new games).

### 3b. Port order

1. **Writing XML:** `FreeColXMLWriter` with its write scopes (save,
   server, and one player's client view), each model and specification
   class's `writeAttributes` and `writeChildren` (about 2,000 lines),
   and the players' cached copies of tiles, which saved games hold and
   the Swift model so far only noted. Checked by writing every input
   game and specification and comparing the XML trees with Java's.
   Saving games needs it too.

   **Status: done.** Every bundled map and saved game writes the same
   XML as Java, for a saved game and for each European player's view,
   with its specification; so do the three rule sets loaded from
   data/rules.
   - **Ported:** `FreeColXMLWriter` and its write scopes (FreeColXML);
     `toXML`, `writeAttributes`, `writeChildren` and `serialize` for
     every game and specification class, in each class's file, and the
     options; `FreeColObject.copy`, `Tile.getTileToCache` and
     `cacheUnseen`; Java's no-intern read scope, so the copies a saved
     game holds are read without registering them, referring to each
     other and to the originals.
   - **Players' views:** each tile keeps each European player's view
     (the tile itself, or a copy of what the player last saw) and what
     the player knows of a native settlement there, replacing the set
     of players who had explored it. A view of a tile with a native
     settlement is saved as a copy even when it is the tile itself, as
     in Java, which writes the tile for that player.
   - **Java behaviour kept, as the oracle shows it:**
     - writing a player's view of another player adds that player's
       tension towards the viewer to the save (getTension stores what
       it makes);
     - working out what a player can see (with fog of war) refreshes
       its views of the tiles it sees, and the save does that part way
       through when it writes a copied view, so a stale view of a tile
       the player can now see is replaced;
     - `canSee` goes by map position, so a copy of a tile counts as
       the tile;
     - a type's own scopes are sorted by `Scope.hashCode` when written;
       required abilities, allowed workers, tile type changes,
       starting units and the founding fathers are written in Java's
       HashMap or HashSet order, so the Swift model keeps those as
       `JavaHashMap`s. Rules read back from written XML can order the
       European starting units differently from the rules they came
       from (copied maps are smaller HashMaps), in Java as here;
     - reading written rules again makes the custom difficulty's
       groups uneditable, in Java as here.
   - **Checked:** `XmlOracle.java` writes the trees (as `XmlTree`
     makes them: attribute order and the order of abilities and
     modifiers do not matter) of four inputs in full and digests of
     all 26, plus the colony game after each player is given a stale
     copy of every settlement tile; Tests/JavaOracle/xml holds them.
     `XMLWritingTests` compares the whole trees, the digests (two maps
     by default, all with FREECOL_ALL_MAPS=1), the stale copies, and a
     saved game read back and written again; `SpecificationWritingTests`
     compares the rule sets with spec-*.xml. Five deliberate bugs were
     each caught: a modifier attribute renamed, copied views written
     in the save scope, the tension side effect left out, copies
     registered when read, and the contact level left out for
     uncontacted players.
2. **The change set:** `ChangeSet` as a list of changes that the UI will
   observe, without the messages, and the server's `See` visibility
   rules.

   **Status: done.** Each player is told what Java tells it, in the
   same order, for every kind of change, and the game is left as Java
   leaves it.
   - **Ported, in a new `FreeColServer` module:** `ChangeSet` with `See`
     and every kind of change (attack, attribute, feature, message,
     move, object, partial, players, remove, spy, stance), the helpers
     with their side effects (abilities, modifiers, history and sales
     are added to the game), and `build(player)`. It gives a
     `PlayerUpdate`: the messages as `PlayerChange` values the UI can
     observe (by priority, keeping the order added; updates merged, and
     feature changes for the same object), plus the settings gathered
     from attribute changes. A `PlayerUpdate` can be written as Java's
     message XML, which is how it is checked. Messages the server's
     code adds itself (new turn and so on) conform to `ServerMessage`
     and are ported as the later steps need them.
   - **Also ported:** `Unit.reduceVisibility` and copying an object as
     a player sees it (`copy(for:)`).
   - **Java behaviour kept:** working out whether a player is told
     asks what it can see, which (with fog of war) refreshes its views;
     move animations are never sent to AI players; a lone message gets
     the update's settings added to its own attributes
     (MultipleMessage.simplify); `addMessage` does not add the message
     to the player.
   - **Checked:** `ChangeOracle.java` reads the colony game, makes its
     first European player human, and records what each of the 12
     live players is told of 19 change sets covering every kind of
     change and visibility rule, including a colony another player can
     see and a unit moving out of sight, and a digest of the game
     after them all (Tests/JavaOracle/changes.json). `ChangeSetTests`
     makes the same change sets and compares the message trees and the
     digest, and checks `See` and server messages directly. Eight
     deliberate bugs were each caught.
3. **A colony's new turn** (`ServerColony.csNewTurn`, `ServerBuilding`,
   `ServerColonyTile`): production, storage, growth, building, liberty
   and education. Checked against recordings of the colonies and
   economy games.

   **Status: done.** Eight rounds of every colony's new turn and
   warnings give the same game, the same messages for every player and
   the same random numbers as Java.
   - **Ported** (in FreeColServer, as extensions of the model's
     classes, since the Swift model has no server subclasses):
     `ServerColony.csNewTurn` and `csNewTurnWarnings` with building
     (new buildings, upgrades with ejected units, units, colonists
     born), production with starvation and famine warnings, the build
     queues' completion actions, custom house exports, free buildings,
     rebels and government messages, teaching and repairs;
     `ServerBuilding` (teaching, repairs, missing input warnings);
     `ServerColonyTile` (resources running out); and the parts of
     `ServerPlayer` and `ServerUnit` these use: selling in Europe and
     spreading trade to the other markets, disposing of a settlement
     and reassigning its tiles, removing and repairing units.
   - **Also:** `ServerGame`, which issues identifiers, and
     `readServerGame` to load a game into one; `checkBuildQueueIntegrity`
     (keeping Java's habit of not checking the item after one it
     drops), `checkForGovMgtChangeMessage`; buildings are `Named`;
     `Messages.scopedBundle`, a task-local message bundle, so a test
     that needs English text is not upset by tests in other languages
     running at the same time.
   - **Not yet ported**, and reported by a `NotYetPorted` error: ship
     names (NameCache), so a colony can not build a ship yet, and
     disposing of a native settlement with a missionary.
   - **Checked:** `ColonyTurnGameMaker.java` makes a game, from the
     colony game, whose colonies are about to build a building, an
     upgrade and artillery (alone in its queue, so built again), have a
     colonist born, train a student, export with a tax, use up a
     resource on a tile another player has seen, and repair a ship,
     with an elder statesman, an empty queue and colonies that starve.
     `ColonyTurnOracle.java` records eight rounds of the colonies'
     turns, in ServerPlayer's order, from a seeded generator
     (Tests/JavaOracle/colony-turns.zip); `ColonyTurnTests` compares
     each round's save tree, messages and generator state. Eight
     deliberate bugs were each caught, three only after the game was
     made to reach them. The rebels' message is not reached: Java
     updates the old rebel percentage as liberty arrives, so the turn's
     own check only sees a change when the colony's size changes too.
4. **The rest of the new turn:** units (moves, improvements, repairs),
   native settlements, Europe and the market, the monarch's raises, and
   `ServerPlayer.csNewTurn`. Checked against `TurnRecorder`'s turns.

   **Status: done.** Everything `ServerGame.csNextTurn` and `csNewTurn`
   reach is ported, and plays as Java does: TurnRecorder's game from its
   first save to turns 5 and 10, and a prepared game for six turns,
   turn by turn, with the same game, messages and random numbers.
   - **Ported** (FreeColServer): `ServerGame.csNextTurn` and
     `csNewTurn` (with whether the Spanish succession is due);
     `ServerPlayer.csNewTurn` (settlements, units, Europe, rebels,
     emigration, upkeep and bankruptcy, natural disasters with all
     their effects, colony warnings, stance reports), `csEmigrate`,
     `csApplyDisaster`, `csDamageBuilding`, `csDamageShip`,
     `csSinkShip`; `ServerIndianSettlement.csNewTurn` (production,
     births, horses, wanted goods); `ServerUnit.csNewTurn` (attrition,
     promotion by experience, moves, improvements and `csImproveTile`,
     fortifying, arriving in Europe); `ServerEurope` (repairs and
     recruits); `ServerColony.destroyBuilding`; the new turn message.
   - **Moved to step 5, as Java does them when a player's turn starts
     (`csStartTurn`) rather than in the new turn:** the market's yearly
     changes and the monarch's actions. TurnRecorder does not run them.
   - **Not yet ported**, reported by `NotYetPorted`: a unit reaching
     America from the high seas (`csMove`, step 6), the Spanish
     succession itself (only whether it is due), the intervention force,
     and Fountain of Youth recruits. Diplomatic sessions have nothing
     to complete until player actions make them.
   - **Model fixes found on the way:** a goods container empties when
     disposed of, as in Java; a settlement's owned tiles come in the
     order of Java's copy of its HashSet, hashed as game objects are
     (`31 * id hash + game hash`).
   - **Checked:** TurnRecorder's saves at turns 0, 5 and 10 are kept
     with the tests; `NewTurnTests` plays the ten turns and compares
     the saves and generator states. `NewTurnGameMaker.java` makes a
     game from the colony turn game with disasters every turn and
     upkeep (and a broke player), pioneers finishing a road and a change
     of terrain, units fortifying and skipping, a ship reaching Europe
     and a damaged one there, a convert dying of attrition, a native
     settlement with food for a birth and horses to breed, a missionary,
     an emigrant, and the year 1620; `NewTurnOracle.java` records six
     turns (Tests/JavaOracle/new-turns.zip), which `NewTurnTests`
     compares turn by turn. Eleven deliberate bugs were planted; ten
     were caught. The one not caught is in a branch the bundled rules
     never reach (timed modifiers on a player, which bankruptcy's
     modifiers are not).
5. **The turn cycle** (`InGameController.endTurn`): ending and starting
   turns, deaths and withdrawals, the monarch's actions, and the REF.

   **Status: done, apart from the REF.** Ending a player's turn and
   going on to the next plays as in Java: every player is sent the same
   changes in the same order, the reply is the same, and so are the game
   and the random numbers, call after call through new turns.
   - **Ported** (FreeColServer):
     - `InGameController`, with `endTurn` and `csMonarchAction` (every
       action). It runs without a network: `isConnected` says which
       players are sent changes, and `deliver` receives them.
       `setMonarchAction` forces an action, as Java's debug hook does.
     - ServerPlayer's `checkForDeath`, `csWithdraw` and `csKill`,
       `csEndTurn` (free buildings), and `csStartTurn` (for Europeans:
       the market's yearly changes, a founding father joining with all
       its events, the fathers offered, the score; for natives: alarm,
       tension, its messages and conversions).
     - The rest of ServerPlayer this needs: `csChangeStance`,
       `csModifyTension`, `csSetTax`, `csRaiseTax`, `ignoreTax`,
       `csMercenaries`, `createUnits`, `loadShips`, `csChangeOwner`,
       exploring, and `csFlushMarket`.
     - ServerIndianSettlement's `csStartTurn`, alarm changes,
       `csCheckTension`, `csChangeMissionary` and `csKillMissionary`.
       Disposing of a settlement with a mission now works.
     - ServerColony's `csFreeBuilding` and `csAddConvert`.
     - Monarch sessions (`Session`, `MonarchSession`), completed
       unanswered at each new turn.
     - `ServerGame.checkForWinner`, `nextPlayer` and
       `isNextPlayerInNewTurn`.
     - The messages: setCurrentPlayer, setDead, chooseFoundingFather,
       monarchAction and gameEnded.
     - `NameCache`'s ship names and mercenary leaders, kept per server
       game. Colonies can now build ships.
   - **Java order reproduced:**
     - Killing a player removes the other players' units in the order
       of Java's HashMap of game objects. `Game.freeColGameObjectsInJavaOrder`
       gives it: by bucket of a table sized for 10000 objects, then in
       the order registered.
     - Java's HashSets of tiles are emulated (`JavaTileSet`), including
       how each was built. The order of colliding tiles depends on it,
       and an early version that started from a Swift `Set` passed only
       some runs.
   - **Not yet ported**, reported by `NotYetPorted`. None can happen
     before player actions exist:
     - the REF arriving (it needs the REF's AI, Phase 4);
     - granting independence (there is no REF until independence is
       declared, step 6; ported in 6e);
     - forts bombarding ships (`csCombat`, step 6; ported in 6d);
     - a goods party, and accepting mercenaries (both are answers to the
       monarch; ported in 6e);
     - high scores for a human winner.
   - **Checked:** `TurnCycleGameMaker.java` makes three games from the
     new turn game. In each the Dutch are human and start, the Europeans
     have gold and a tax, and each is about to recruit a founding father:
     - monarch: the French and English are at war, the Dutch and Spanish
       at peace. The fathers are La Salle (already joined), John Paul
       Jones, Pocahontas, Coronado and Fugger (with a boycott to lift),
       and a Dutch missionary is about to convert;
     - deaths: a native nation with a Dutch mission dies, the Spanish
       die, and the English have only a ship (so they are given a
       colonist). The fathers are De Soto, and Las Casas with a convert;
     - fathers: Magellan, Brewster, Bolivar and Paine.

     `TurnCycleOracle.java` runs Java's own `endTurn` on them. Every
     player is connected through a connection that records what it is
     sent, so nothing reaches a network or the AI. It records four
     rounds of the monarch game (forcing each monarch action once), two
     of the deaths game and one of the fathers game, 84 calls in all, in
     Tests/JavaOracle/turn-cycles.zip. `TurnCycleTests` compares every
     call. Making the oracle's server first matters: making it fills
     Java's static cities of Cibola from an unseeded generator, which
     the game read afterwards replaces.
   - **Not reached:** the monarch's mercenaries are never offered,
     because under these rules `loadMercenaries` finds none the player
     can buy. The random numbers it uses are still checked.
   - **Planted bugs:** 15 deliberate bugs were planted and 13 were
     caught. The two that passed:
     - comparing tension limits with `<` instead of `<=` changes
       nothing, since equal limits mean the same level, which returns
       earlier;
     - the yearly market change's larger amount for its randomly chosen
       goods type only matters if that type has been traded, which it
       never was in these games.
6. **Player actions as commands:** moving, building colonies, trading,
   combat (`csCombat`), equipping, Europe, founding fathers and
   diplomacy (the sessions), each a typed command.

   Java has about 70 of these. They are ported in five parts:
   - **6a.** Units, colonies, goods, Europe.
   - **6b.** Moving, with exploring, lost city rumours, first contact,
     naming regions, and sailing to and from Europe.
   - **6c.** Dealing with natives: scouting, learning, missions,
     inciting, tribute, gifts, trade and demands.
   - **6d.** Combat, and forts bombarding ships.
   - **6e.** Diplomacy, the answers to the monarch, declaring
     independence, and the REF.

   **6a status: done.** The commands for managing units, colonies and
   goods, Europe and treasure behave as Java's server does. That covers
   what every player is sent, the reply, the game, the random numbers,
   and which commands are refused.
   - **`PlayerCommand`**: a typed command for each of 28 messages. It
     carries identifiers and values as Java's message does, and
     `PlayerCommand(tag:attributes:children:)` reads it from the message
     XML, as a network would.
   - **`InGameController.perform(_:by:)`** checks a command as the
     message's `serverHandler` does, then carries it out as
     InGameController does. A refusal throws `CommandRefused`, where
     Java returns a `clientError`.
   - **The commands:**
     - units: change state, work type and improvement, work, put
       outside, join colony, clear speciality, disband, rename, set
       destination, embark and disembark, assign a teacher, equip for a
       role;
     - colonies: set the build queue and the goods levels, pay for a
       building, claim land (free, bought, or stolen), build a colony
       (European), abandon a colony;
     - goods: load and unload, in a colony or in Europe (buying and
       selling), and pay arrears;
     - Europe and the player: recruit, train, cash in treasure, choose a
       founding father, name the new land.
   - **Also ported:** `NameCache`'s settlement names;
     `buyInEurope`, `csClaimLand`, `csLoseLocation`,
     `updateCurrentFather`, `csSeeNewTiles`, `exploreForSettlement`;
     equipping in Europe (the server's `equipForRole`), in colonies
     and in native settlements; `csEvictUsers`; `csEmbark`;
     `Europe.increasePrice`; `isWorkerAllowed` for tile improvements;
     `Game.settlement(byName:)` and `findFreeColLocation`.
   - **Not yet:**
     - natives building a settlement (a `NotYetPorted` error);
     - the trade route commands, rearranging a colony, naming a region
       (it comes with moving, 6b);
     - chat, game state and the like, which belong to the network
       layer.
   - **Checked:** `CommandGameMaker.java` makes a game from the new turn
     game. The Dutch are human, rich, taxed, owe arrears and have
     fathers on offer. At a Dutch port there are a treasure train, a
     caravel and three colonists outside the colony (one has used some
     of its moves), with a pioneer beside it; a merchantman with furs is
     in Europe; and a colonist stands on open land.

     `CommandOracle.java` has Java's server handle 45 messages through
     each message's own `serverHandler`, with every player connected
     through a recording connection. Four of the messages are meant to
     be refused. Each message is made for the game as it then is, and
     its XML is recorded (Tests/JavaOracle/commands.zip, 125 KB).
     `CommandTests` reads each one into a `PlayerCommand` and compares
     everything per command.
   - **Planted bugs:** 14 were planted. The first try caught only six,
     because the game gave the code nothing to change: no tax, no
     moves or experience to lose, a queue needing only hammers, and a
     unit whose price does not rise. After the game and script were
     strengthened, 12 were caught. The two still passing:
     - leaving out the join command's clearing of moves changes nothing,
       as entering the colony sets a state that clears them, in Java as
       here;
     - disembarking where there are new tiles to see is not reached,
       since everything round the port is already seen.

   **6b status: done.** Moving behaves as Java's server does, and so do
   new turns that bring ships across the high seas.
   - **Commands:** `move`, `moveTo` (to Europe, the map or a settlement,
     turning round if already at sea), `newRegionName` and
     `declineMounds` join `PlayerCommand`.
   - **`Unit.csMove`** ports Java's move:
     - exploring, and the tiles that go out of sight;
     - a first landing naming the new land;
     - every lost city rumour: burial grounds, vanishing, nothing (the
       Mayan years too), learning, a tribal chief, a colonist, mounds,
       ruins, cities of Cibola, the Fountain of Youth;
     - first contact with natives, and native settlements meeting a
       European;
     - natives claiming land near home;
     - waking sentries;
     - units leaving a ship in a colony;
     - being slowed by enemy ships;
     - discovering a region.
   - **Also:**
     - the Fountain of Youth's recruits (chosen by a human, or made for
       an AI);
     - arriving in America from the high seas at the new turn, which
       step 4 left as `NotYetPorted`;
     - `Region.checkDiscover`, `discover` and the server's `csDiscover`;
     - `LostCityRumour.chooseType`;
     - `NameCache`'s new land, region, Cibola and "nothing" names;
     - `csContact` and `csNativeFirstContact`;
     - the newLandName, newRegionName, firstContact and fountainOfYouth
       messages.
   - **Not yet** (`NotYetPorted`, both need diplomacy sessions; both
     ported in 6e):
     - first contact between Europeans;
     - natives offering land at a first landing on it.
   - **Java behaviour kept:**
     - a preset "learn" rumour becomes "nothing" for a unit that can
       learn, as Java's check is the wrong way round;
     - ruins found with mounds can fall through to the burial ground
       case and stay ruins;
     - a city of Cibola with none left becomes ruins, but keeps Cibola's
       message key.
     Java shuffles its extra river names with its global generator,
     which no one can repeat; here they come in order.
   - **Checked:** `MoveGameMaker.java` makes a game from the command
     game, with units beside each thing moving reaches, each with the
     tile to move to as its destination:
     - a first landing;
     - a rumour of each type, and one whose type is chosen;
     - mounds to leave;
     - natives not yet met;
     - an undiscovered region;
     - a French sentry;
     - a French frigate at war;
     - a caravel with a colonist beside the port.

     The game also turns on disembarking in colonies (the FreeCol rules
     turn it off) and still has the seven cities of Cibola to find.

     The command oracle's moves script moves them, names the region,
     recruits from the fountain, refuses a move into water, sails ships
     to the map and to Europe (turning round), and plays four new turns
     for them to arrive, recorded as the turn cycle does. That is 29
     steps, in Tests/JavaOracle/commands.zip with the 6a commands
     (328 KB). `CommandTests.moves` compares every step.
   - **Planted bugs:** 18 were planted. The first run caught 13; the
     game was then made to reach what four of the misses needed (the
     option, the cities of Cibola, the French sentry, an active
     passenger), and 16 are caught. The two still passing:
     - putting the passengers on sentry: the only passenger leaves the
       ship in the colony and becomes active anyway;
     - the Fountain of Youth's count of recruits still to choose: it is
       server state, and only matters after more recruits than the
       script makes.

   **6c status: done.** Dealing with natives behaves as Java's server
   does, from both sides: the European's commands, and the natives'
   answers and demands, which the AI sends in a game.
   - **Commands:** ask about and learn a skill, scout a settlement,
     speak to the chief, establish and denounce missions, incite (asking
     the price, and paying), demand tribute, trade (open, sell, buy,
     gift, close, and every answer the natives can give), deliver a
     gift, the natives' gifts and demands (and the colony's answer), and
     nation summaries.
   - **Also:**
     - the native trade and demand sessions;
     - `csVisit`, `csBuy`, `csSell`, `csGift`, `csCompleteNativeDemand`;
     - `NationSummary`;
     - native trades written as XML;
     - `Unit.adjacentSettlement`;
     - the nationSummary, scoutSpeakToChief, incite, indianDemand and
       nativeTrade messages.
   - **Commands now carry whole objects:** a command can hold a
     `CommandElement`, a small Sendable XML tree for objects a message
     carries whole (goods, a native trade), read into the game when the
     command is carried out.
   - **Java behaviour kept:**
     - every native trade's identifier is empty, and Java's equality
       goes by identifier, so `mergeFrom` between the server's session
       and a trade sent to it does nothing; each side's trade comes from
       the messages it was sent;
     - a demand without a result is "done";
     - enumerated attributes are written in lower case and read in any
       case.
   - **Not yet:** Java also ends a native demand, refused, after a
     timeout in real time. Here only the new turn ends it.
   - **Checked:** `NativeGameMaker.java` makes a game from the command
     game. Dutch units stand by native settlements set up for each case:
     - a settlement teaching expert farming (not a capital, and with no
       Dutch mission, either of which keeps the skill), and a hateful
       one;
     - seven settlements no one has scouted, and a hateful one;
     - one without a mission, and one with a French mission;
     - two to incite against the French;
     - one for tribute;
     - one to trade with, stocked to sell and given goods it wants;
     - one to open a trade with and close it with nothing traded.

     Braves stand by the Dutch port to give and demand, their home
     content with the Dutch.

     The command oracle now writes every message as XML and reads it
     back before handling it, as a server receives it. Its natives
     script plays both sides of trades and demands, each side using the
     trade it was last sent, as a client would. That is 42 steps (four
     refused). `CommandTests.natives` compares every step. The three
     scripts are in Tests/JavaOracle/commands.zip (475 KB).
   - **Planted bugs:** 17 were planted. The first run caught 11. The
     game then gained what five misses needed:
     - a learner's settlement that drops the skill;
     - more scouts, so a chief tells tales;
     - a trade closed with nothing traded;
     - a home settlement with alarm to calm;
     - a trader's settlement with goods to sell.

     After that 15 are caught. The two still passing:
     - the expert missionary's bonus to denouncing, which only matters
       when the random roll lands near the threshold;
     - merging trades the Swift way instead of Java's, which makes no
       difference here, as each side's own trade carries the prices.

   **6d status: done.** Combat behaves as Java's server does.
   - **Commands:** attack, and loot cargo (taking goods a won sea battle
     offers).
   - **Also:**
     - `csCombat`, with every combat result: automatic defence, burning
       missions, capturing (equipment, colonies, converts, units),
       damaging and sinking ships (attacked, bombarded, or in a captured
       colony), demoting and promoting, destroying colonies and
       settlements, ships evading, looting ships, losing equipment,
       pillaging and slaughtering;
     - the stance and tension that follow (privateers only mark their
       victims, Europeans fighting go to war, burning a native capital
       makes the natives surrender), and the winner moving in;
     - `Colony.csChangeOwner`;
     - the loot session and the lootCargo message;
     - forts bombarding enemy ships at the start of a turn (until now
       this stopped as not ported).
   - **Checked:** `CombatGameMaker.java` makes a game from the command
     game. The Dutch are at war with the French and have met the natives
     nearest their port, who are angry with them. Dutch attackers stand
     beside their targets:
     - six veteran soldiers beside French soldiers;
     - a soldier beside an unarmed colonist;
     - two dragoons beside French colonies;
     - a soldier beside a brave;
     - two dragoons beside native settlements, the first left with one
       defender;
     - a frigate beside a merchantman with cargo, and a privateer beside
       a caravel.

     Two armed braves stand beside the Dutch port, which has a fort with
     a French frigate beside it.

     The oracle's combat script attacks with each, loots the cargo it is
     offered, starts the Dutch turn so the fort bombards, plays a new
     turn, and attacks again. That is 28 steps (two refused). Between
     them they demote and capture soldiers, take a brave's equipment,
     slaughter braves, defend a settlement with automatic equipment,
     destroy a native capital (burning its missions, and the natives
     surrender), damage and evade ships, loot cargo,
     capture two colonies and capture units. `CommandTests.combat`
     compares every step. The four scripts are in
     Tests/JavaOracle/commands.zip (544 KB).
   - **Not reached by the game:** sinking ships, natives destroying or
     pillaging a colony, converts and promotion.
     These are ported from Java but not yet compared.
   - **Planted bugs:** 16 were planted and 12 are caught: the captor
     not moving into a colony, plunder, the treasure train, the atrocity
     score, war on natives, moves left after attacking, no loot offered,
     the loot not shown, a captured unit's moves, the attack sound, a
     brave's captured equipment going home, and the bombardment
     message. The four still passing:
     - the defender's tile not marked after a demotion, which other
       changes send anyway here;
     - the tension a native surrender sets, which making peace then
       resets, in Java too;
     - the tension from slaughtering a brave in a settlement, which ends
       at the same value here;
     - a ship's hit points from the combat model, which no result here
       sets (damage is set by the result handlers).

   **6e status: done.** Diplomacy, the answers to the monarch, declaring
   independence and the REF giving up behave as Java's server does. With
   this, step 6 is done.
   - **Commands:** diplomacy (proposing, counter-proposing, accepting
     and rejecting, from a unit or from the colony it deals with),
     answering a first contact with natives, answering the monarch,
     declaring independence, and ending the turn.
   - **Also:**
     - `DiplomaticTrade` and its trade items (gold, stance, colony,
       unit, inciting), read and written as XML;
     - the diplomacy session, `csDiplomacy`, `csAcceptTrade`, and first
       contacts between Europeans (a peace treaty to agree) and at a
       first landing on native land (the land offered);
     - a goods party when a tax raise is refused, and accepting
       mercenaries (or the monarch's displeasure when they can not be
       paid for);
     - `declareIndependence`, with the REF's player made (as an AI
       player that does nothing, until the AI is ported), the
       continental army mustered, a native ally and enemy, and
       mercenaries offered;
     - `csGiveIndependence`, when the REF is defeated at the start of
       its turn;
     - the Spanish succession, which the REF's turns reached
       (`csSpanishSuccession`).
   - **Java behaviour kept:**
     - a session can not be made while a complete one with its key has
       not been looked up since, as Java's constructor checks its map
       directly;
     - finding a contact session finds complete ones too;
     - a new player's `immigrationRequired` is 0 until the pre-game sets
       it.
   - **Not yet:** the REF arriving, which needs the REF's AI (Phase 4).
     Java also ends a diplomacy session, refused, after a timeout in
     real time; here only the new turn ends it.
   - **Checked:** `DiplomacyGameMaker.java` makes a game from the
     command game. The Dutch have not named the new world, are at peace
     with the French, have Jan de Witt, liberty enough to declare
     independence and a tax to raise. The French have gold. The Dutch
     have not met the English, the Spanish or two native nations. Dutch
     units stand ready:
     - a colonist on a caravel beside land of the first native nation;
     - a scout two tiles from a settlement of the second;
     - two soldiers two tiles from an English and a Spanish colonist;
     - two scouts and a soldier beside French colonies, and a
       merchantman with furs beside a coastal one.

     The monarch's expeditionary force is two regulars and a
     man-of-war, so the REF gives up at once.

     The oracle's diplomacy script lands (the land is offered and
     accepted), names the new world, meets the second natives (peace
     refused), meets the English (peace) and the Spanish (no peace),
     negotiates with the French (gold for inciting them against the
     Spanish, with a counter-proposal), buys a colony, demands tribute
     (refused), trades from the merchantman, and answers with no session.
     The monarch raises the tax (accepted), again (refused: a goods
     party), and a third time (ignored until the new turn). The Dutch
     declare (and again, refused), accept the mercenaries offered, and
     end turns until the REF gives independence. That is 48 steps (five
     refused). Java's REF has an AI, which this does not compare; the
     oracle gives Java's server an AI main so it can make the REF,
     records what the REF is sent as it is made, and records it as the
     others after. `CommandTests.diplomacy` compares every step. The
     five scripts are in Tests/JavaOracle/commands.zip (807 KB).
   - **Planted bugs:** 20 were planted and 18 are caught: the
     agreement's version, the gold received, the incited war not shown,
     the traded goods, a unit's moves after a session and after a
     contact, the offered land not given, no mission ban and less
     tension when peace is refused, a wrong answer to the monarch
     accepted, the arrears of a goods party, free mercenaries, the
     declaration's score, the native ally not hating the REF, the REF
     knowing nothing of the map, the units in Europe kept, the
     independent nation still taxed, and units' moves in the Spanish
     succession. The two still passing:
     - reassigning a ceded colony's units, which makes no difference
       for this colony;
     - a larger continental army, as every unit that could change
       already did.

7. **Map and game generation** (`server/generator`): checked by
   generating the same seed as Java.

   **Status: done.** A new game is made as Java's server makes it, and
   from the same seed and options it comes out the same, object for
   object, with the generator left in the same state.
   - **Ported:**
     - `LandMap`, with its four land generators (classic, continent,
       archipelago, islands);
     - `TerrainGenerator`: tile types by latitude, temperature,
       humidity and forest; mountain ranges and hills; rivers (`River`,
       `RiverSection`), with deltas and great rivers; lakes; land
       regions split to at most 75 tiles; fish and resources; the
       style of water tiles;
     - the predefined regions (`ServerRegion.requireFixedRegions`):
       polar, the nine land regions by thirds of the land, and the
       oceans, filled from the edges; `Region` gained the server's
       size and bounds;
     - `SimpleMapGenerator`: native settlement sites, capitals and
       settlements by nation area or region, their land grown, the
       skills taught (and moved so every new world goods type has its
       expert), their goods and braves; lost city rumours;
     - `EuropeanStartingPositionsGenerator`: the starting units, and
       start tiles in each of the three ways (classic, random,
       historical), from map areas or the map's edges;
     - the new game (`ServerGame.newGame`, `startNewGame`, `buildGame`):
       the nation options, the cities of Cibola, the unknown enemy, a
       human player logging in, a player for every other nation, the
       map, the price options (`Specification.generateDynamicOptions`),
       each European's immigration target, gold, recruits and prices
       (`randomizeGame`), and the natives at peace with each other.
   - **Java behaviour kept:**
     - `RandomIntCache` draws with `Random.ints`, which since JDK 17
       takes the low bits of `nextInt()`, not `nextInt(bound)`;
     - `java.awt.Rectangle`'s int arithmetic, which regions rely on
       with widths of Integer.MAX_VALUE;
     - only the polar regions are offered as parents of the new
       regions (`requireFixedRegions` returns the polar and ocean
       regions, not the nine land regions), and those nine are added to
       the map twice;
     - a skill producing nothing (the scout) is weighted by the null
       key of Java's map, which nothing adds to;
     - each AI player Java makes takes a seed from the server's
       generator; here the seed is drawn and kept (`Player.aiSeed`) for
       when the AI is ported. The unknown enemy's is drawn last, as
       Java's AI finds it.
   - **Fixed on the way:** `Settlement.ownedTiles` copied the tiles as
     `new HashMap<>(map)` does, but Java's `getOwnedTiles` is
     `new HashSet<>(set)`, whose table is never smaller than 16, so
     settlements with fewer than 12 tiles listed them in another order.
   - **Not yet:** importing a map, the debug mode's extra units, and
     the AI itself.
   - **Checked:** `MapGenOracle.java` records five maps (one of each
     land generator, hot and cold, two other sizes), made as
     `SimpleMapGenerator.generateMap` begins, each with its land map,
     saved game and generator state. With `--games` it records three
     whole new games for a human Dutch player, made by Java's server
     (`FreeColServer.buildGame`, called directly with a seeded
     generator). The oracle makes Java's static cities of Cibola fresh
     for each, as the server's own unseeded game would otherwise fill
     them first. `MapGenTests.terrain` and `MapGenTests.newGames`
     compare them. The recordings are in Tests/JavaOracle/mapgen.zip
     (452 KB). `-Dmapgen.log=true` prints Java's generation log, and
     `-Dmapgen.save=prefix` saves the games, for finding where Swift
     differs.
   - **Planted bugs:** 23 were planted and 20 are caught, across the
     land generators, terrain types, land regions, hills, rivers and
     deltas, fish, water styles, lakes, ocean filling, rumours,
     settlement growth and skills, starting tiles, native alarm, the AI
     seeds, settlement goods, and the owned tiles' order. The three
     still passing:
     - splitting the land in thirds with > for >=, which only matters
       when a row's total lands exactly on a third;
     - starting passengers left awake, whose saved state comes out the
       same in these games;
     - starting prices not flushed, which only clears the price change
       record, and nothing reads it before the first turn.
8. **The engine actor** and snapshots for the UI.

   **Status: done.** With this, Phase 3 is done; the milestone's turns
   with computer players came with the AI (Phase 4 step 4).
   - **`FreeColEngine`**, a new module above `FreeColServer`, is what
     the user interface uses. `GameEngine` is an actor that owns one
     single-player game:
     - it starts a new game (rules, difficulty, map and game options,
       a seed, the player's name) or loads a saved game, Java's or its
       own;
     - `perform` carries out one of the human player's commands, or
       says why it was refused, changing nothing;
     - `endTurn` plays the other players' turns, through the new turn,
       until it is the human's turn again. Until the AI is ported, the
       computer players end their turns at once;
     - `save` writes a saved game as Java's server does (Java loads it),
       without the AI's objects, which are not ported;
     - `snapshot` describes what the human can see.
   - **Snapshots** are `Sendable` values, so the interface can keep them
     and read them on any thread, and nothing of the live game leaves the
     actor. A `GameSnapshot` has the turn, the players (others' gold
     hidden), the map as the player last saw each tile (unexplored tiles
     blank, units only where it sees them now), the player's units,
     colonies (buildings, work tiles, goods, build queue), the others'
     settlements as last seen (skills once known, alarm), Europe's
     recruits and units, market prices, and the turn's messages,
     translated. Objects are named by identifier and types by their
     specification identifiers.
   - **What happened** comes back with each command and turn as
     `EngineEvent`s: units moving and attacks to show, and messages.
   - **Java behaviour kept:** loading forgets whose turn it was, and the
     first human player takes it, as when it logs in (LoginMessage).
   - **Also:** a zip writer (`ZipArchive.archive`), deflating as Java's
     JarOutputStream does.
   - **Checked:** `GameEngineTests` plays through the actor: a new game
     (the same from the same seed), a ship sailing and a bad command
     refused, turns ended, a game saved and loaded (the same snapshot
     and generator, and the same next turn), one of Java's saved games
     loaded, and snapshots read in another task. A game the engine saved
     loads in Java. Of eight planted bugs, six are caught: others' gold
     shown, computer players never ending their turns, the turn lost on
     loading, moves not shown, the generator not saved, and unexplored
     tiles shown. Units shown on tiles out of sight are not, as none of
     these games has another player's unit out of the player's sight.

## Phase 4: AI (~25k lines)

- **Option A:** port `server/ai` faithfully (`EuropeanAIPlayer`,
  `NativeAIPlayer`, missions, `AIColony`). This is the largest block of
  pure logic, but it's mechanical once the model exists.
- **Option B:** start with a simplified AI so the game is playable sooner,
  then port the full one.
- **Recommendation:** a quick version of B to unblock testing the UI, then
  A. The comparison tests from Phase 3 cover the AI too.

**Chosen: A, a faithful port**, as the user interface was not yet
waiting on it, and a faithful AI makes the Phase 3 milestone (turns with
computer players matching Java's) possible. About 25,200 lines:
`server/ai` (24,300) and `server/ai/military` (900).

### 4a. How the AI is checked

Java's AI runs each turn, and each answer to the server, in a new thread
(`AIPlayer.invoke`), and the AI players answer each other's messages, so
a plain recording would not repeat. Otherwise the AI is deterministic: it
has no clocks and no unseeded generators, and each AI player has its own
generator seeded from the server's when it is made. An AI's requests go
straight to the server's handler and the reply comes straight back, on
the calling thread.

So the AI oracle runs Java's AI with a patched copy of `AIPlayer` (kept
with the oracle tools, ahead of the game's classes on the class path)
whose `invoke` does the work at once instead of in a thread. Then ending
the human player's turn plays every computer player's turn in order, and
the game after each round is recorded with its generators. The patch can
also keep some players' AI idle (they only end their turns), so the
natives' AI can be checked before the Europeans' exists.

### 4b. Steps

1. **The natives' AI:** `AIMain`, `AIObject`, `AIPlayer`, `AIUnit`,
   `MissionAIPlayer`, `Mission`, `NativeAIPlayer` and its missions
   (wandering, hostile wandering, idling and defending at settlements,
   bringing gifts, demanding goods, seeking and destroying). Checked by
   rounds of new games with only the natives' AI working.
2. **The Europeans' colonies:** `AIColony`, `ColonyPlan`,
   `WorkLocationPlan`, `TileImprovementPlan`, the wishes and `AIGoods`.
3. **The Europeans' units:** the missions (building colonies,
   pioneering, scouting, transport and `Cargo`, wishes, working in
   colonies, treasure, missionaries, privateers, escorts), the military
   coordinator, and `EuropeanAIPlayer`. Checked by rounds with every AI
   working.
4. **The REF's AI**, the AI's objects in saved games, and the engine
   using the AI for its computer players. Then the Phase 3 milestone:
   many rounds of computer players matching Java's.

**Step 1 status: done.** The natives' AI plays as Java's does.
- **`FreeColAI`**, a new module between `FreeColServer` and
  `FreeColEngine`, holds the AI:
  - `AIMain`: an AI object for each computer player, unit (and, later,
    colony). It is told of new objects, of objects removed and of
    owners changing, through a listener `Game` now has, as Java's is.
    It hands each computer player what it is sent, message by message.
  - `AIPlayer`: each player's own generator (seeded from the server's
    when the player was made, the seed kept from step 7), its requests
    as `PlayerCommand`s, and its answers: founding fathers, the
    monarch, first contacts, demands, loot, native trade, names and
    nation summaries. A request is reported as answered even if refused,
    as Java's server API does.
  - `MissionAIPlayer`, `AIUnit` (with `ValuedAIObject` and
    `TransportableAIObject`), and `Mission`, with travelling to a
    target, random moves, and clearing blockages.
  - `NativeAIPlayer`: stances from tension, trading goods between
    settlements, arming braves, defending settlements against threats,
    gifts and demands, missions for the rest, and the natives' side of
    trades.
  - The missions: wandering, hostile wandering, idling at and defending
    settlements, bringing gifts, demanding goods, seeking and destroying.
  - `EuropeanAIPlayer`'s answers (tax raises, with trade suppressed in
    Europe on refusal; mercenaries; founding fathers; native demands).
    Its turns, and its diplomacy, come in steps 2 and 3.
- **Java behaviour kept:**
  - seeking and destroying works out a unit target's score and drops
    it, so only settlements are ever chosen;
  - a demand's tribute goes into the settlement directly, not through
    the server;
  - errors in a unit's mission are caught and the next unit goes on.
- **Checked:** `AIOracle.java` records rounds of Java's AI with the
  patched `AIPlayer`, the Europeans' AI idle: a new game (ten rounds),
  the command game with its colonies (twenty rounds, the AI made
  afresh as Java's server does for a saved game without one), and a
  war game from it (`NativeAIGameMaker.java`, twenty rounds): the
  natives at war with the Dutch (hating them) and the Spanish (angry),
  so they demand goods and attack, happy with the French and the
  English, so they bring gifts, nine Dutch soldiers beside their
  settlements, and gifts and demands likelier. `NativeAITests` plays
  all three and compares, after every round, the game, the server's
  generator and each AI player's own generator (which drifts unseen
  before it shows in the game), and that the AI met nothing unported.
  The recordings are in Tests/JavaOracle/ai.zip (275 KB).
- **Java behaviour kept (found by the war game):** Java's `int`
  arithmetic wraps. A path the search has not settled has 2^30 turns,
  and seek-and-destroy's `1020 - turns * 100` wraps back to 1020, so a
  colony out of reach scores as if one turn away. The AI's scores and
  `RandomChoice`'s totals wrap as Java's do, and casts from `double`
  saturate.
- **Planted bugs:** 5 of 16 caught: wander directions, no arming, no
  stances, first-turn defenders, and the attack tension limit. The 11
  missed change weights and tie-breaks that the three games reach only
  with a single choice, or not at all: the gift and demand weights, the
  home and threat bonuses, the raid and defender values, the fortify
  count, a lone defender, a collected gift, aborting invalid missions,
  and spending moves after wandering. These games show the natives'
  AI matching Java where it is reached, not that every rule is right.
  The European games of steps 2 and 3 will reach more of it.

**Step 2 status: done.** The Europeans' colonies are run as Java's
are.
- **The colonies' AI** in `FreeColAI`:
  - `AIColony`: its exports (which goods to export in full and which
    only to keep the warehouse from filling, and the goods to ship);
    plans to improve the tiles worked, keeping a forest; wishes for
    experts, more people and goods; and rearranging the workers when
    due. Rearranging explores neighbouring rumours, claims free tiles
    (and takes native land if defended), chooses what to build, tries
    the workers on a copy of the colony, has the server apply the
    arrangement, and sets when to rearrange again (before food runs
    out or a warehouse fills). It recovers a colony left with no one
    working, and hears from the colony when it should rearrange
    sooner (Java's `REARRANGE_COLONY` property change).
  - `ColonyPlan`: what to build, by weights for each kind of
    buildable; the two best raw materials; plans for producing goods
    at each work location, the most wanted first; and the trial
    assignment of workers (outdoor experts outside, workers greedily
    to the plans with food when needed, backing out of starvation and
    of running out of raw materials, then experts swapped into their
    work and the rest armed).
  - `WorkLocationPlan`, `TileImprovementPlan`, `Wish`, `GoodsWish`,
    `WorkerWish`, `AIGoods` and `WorkInsideColonyMission`.
  - `EuropeanAIPlayer`: the colony part of its turn: stances (a recent
    peace treaty holding by chance), the conquest nations' hatred of
    natives after turn 100, the badly defended colonies, updating the
    colonies, the maps of tile improvements, wishes and transport, and
    three passes of rearranging the colonies.
  - `AIMain.Works.colonies` works the natives and the Europeans'
    colonies only: the units' other missions, cheating and buying (step
    3) are left out, and the mission getters give none, as in the
    oracle's patch.
- **The model and server:** `Colony.copyColony` and
  `getCorresponding`, a colony's rearrange listener, fired where
  Java's is, the `rearrangeColony` command (Java's
  `RearrangeColonyMessage` and `InGameController.rearrangeColony`),
  `TileImprovementType.improvementValue` for a tile, and
  `WorkLocation.productionOf`.
- **Java behaviour kept:**
  - `WorkLocationPlan`s have no identifier, so Java's `equals` finds
    them all equal and `List.remove(plan)` removes the first plan in
    the list, whichever plan was meant;
  - retrying a plan for more raw material keeps the list the first
    plan came from, so a food plan's list may lose a plan instead;
  - `ColonyPlan.refine` can insert at index -1 and throw, which stops
    the AI's turn (recorded as an error here, so a test would show it);
  - the goods types to export are shared by all AI colonies in Java,
    but each colony sets them before using them, so each keeps its own.
- **Checked:** the oracle runs with a patched `EuropeanAIPlayer` as
  well (`-Dfreecol.oracle.aiWorks=colonies`), which works only the
  colonies, and `AIOracle.java` records, after every round, what the AI
  keeps for each colony: the next rearrangement, the plan's buildables,
  and the wishes, tile improvement plans and exports with their
  identifiers and values. `NativeAITests` plays twenty rounds each of
  the command game, the war game, and a game made for the colonies'
  AI (`ColonyAIGameMaker.java`: a rumour beside a colony with
  colonists to explore it, tiles to claim, colonies nearly out of food
  or lumber, and a colony with no one working). Every round's game,
  generators and AI colonies match Java's. The recordings are in
  Tests/JavaOracle/ai.zip (602 KB).
- **Not reached by these games:** retrying and giving up for raw
  materials, subsisting and the harmless placement of a last worker,
  swapping a waiting expert in, a failed trial, and taking native land
  (which needs a defender with a mission, step 3).
- **Planted bugs:** 14 of 20 caught: the goods wish value, the worker
  wish decay, the export minimum and level, the forest minimum, the
  rearrangement horizon and warehouse limit, no claims, unsorted
  wishes, the fish and liberty weights, the least-skilled tie-break,
  the soldiers' order, and no rearming. The 6 missed: the turnover
  turns (starvation is reached, but not at the edge), removing the
  plan meant rather than the first (the lists' first plans fail in
  these games), the national bonus, the tie between equal tile
  improvements, the server not retrying a full work location, and one
  rearrangement pass instead of three (the later passes find nothing
  due). As for the natives, these games show the colonies' AI
  matching Java where reached.

**Step 3 status: done.** The Europeans' AI plays as Java's does, with
every computer player working.
- **Transport:** `Cargo` (where carrier and transportable meet, where
  it is dropped, and the turns it takes), and `TransportMission`
  (checking its cargoes, loading and unloading where it is, the order
  of its targets by Java's permutations, taking on the best cargo and
  what is easily carried, attacking or dodging blockages). AI units and
  goods join and leave carriers, and plan deliveries.
- **The missions:** building colonies (claiming, buying or stealing the
  land), pioneering, realizing wishes, cashing in treasure, scouting,
  missionaries, privateering and escorting, with working inside
  colonies from step 2.
- **The military coordinator** (`MilitaryCoordinator`, `DefensiveMap`,
  `DefensiveZone`): defenders for the colonies, by the zones of land
  around them, counterattacks, artillery attacks with escorts, and the
  rest defending or wandering.
- **`EuropeanAIPlayer`:** the first turn's missions for the units
  aboard ships; Java's cheats (lifting boycotts, equipping scouts and
  pioneers, units for wishes, ships); buying ships, artillery,
  dragoons and wished-for workers in Europe; giving units missions to
  quotas of builders, scouts and pioneers, then simple missions, then
  the ships, then fallbacks; three passes of rearranging colonies,
  giving missions and carrying them out; and diplomacy (judging trades
  by strength, dropping the worst items, Franklin's peace).
- **Fixed in the model:** `PathNode.direction` read the previous node,
  which is weak, so a node kept without its path's head lost its
  direction; it now keeps the previous tile, which the map holds. The
  path search's cache was one global shared by every thread, so tests
  running at once could corrupt each other's (the intermittent crash
  of steps 1 and 2); it is now task local. Native settlements on the
  server work out their most hated player whenever an alarm is set, as
  Java's `ServerIndianSettlement` does, and alarms changed in place are
  stored without it.
- **Java behaviour kept:**
  - Java's naval strength ratio looks for the player among the other
    players, so its own strength is always zero (and the naval cheat
    only happens with no navy at all);
  - the military coordinator's counterattacks check the turns of a
    path's first node, which are always zero;
  - realizing a wish gives the unit a new mission and then drops it;
  - a transport mission that turns privateer drops the new mission;
  - `PioneeringMission`'s failure drops the mission even when told to
    continue;
  - missions keep a target colony that has been destroyed;
  - Java's urgent transportables are always none, so supply-driven
    transport allocation does nothing.
- **Made repeatable in the oracle:** Java's military coordinator keeps
  units in identity hash sets, whose order follows identity hash codes
  and so differs from run to run; the oracle's patched
  `MilitaryCoordinator` keeps them in the order they came, which the
  Swift port follows, and the hash sets they come from are in Java's
  `HashSet` order (from `AIUnit.hashCode`, here `javaHash`).
  `buyShip` shuffles with Java's unseeded generator; the patch keeps
  the specification's order. Diplomacy scores trade items in a
  `HashMap`, whose order for stances also follows an enum's identity
  hash; the items' order is used, which matters only for offers of
  several items.
- **Checked:** with every AI working, `AIOracle.java` also records
  each European AI unit's mission, target and carrier after every
  round. `NativeAITests` plays a new game (ten rounds) and the command,
  war, colony and units games (twenty rounds each), all matching Java's
  every round: the game, the generators, the AI colonies and every AI
  unit's mission. Tests/JavaOracle/ai.zip holds all eleven AI
  recordings (1.2 MB).
- **The units game:** `UnitAIGameMaker.java` makes it from the war
  game, for what the other games never reach:
  - the European AIs have gold to buy units with (they had none);
  - six French units wait on the docks, one short of buying a ship;
  - each AI has a seasoned scout;
  - the Spanish have three artillery on open land, so one is left
    after two go to their larger colonies, with dragoons exactly seven
    turns away, as measured by Java;
  - free English colonists stand on open land;
  - English privateers have laden Dutch ships beside them, one of
    them a galleon worth a little more than the colony next to it.
  Its first runs found two port bugs:
  - privateers read a ship's raw visible goods count, which is -1
    until set, instead of Java's value, which falls back to the goods
    carried, so they never went after cargo;
  - the seek-and-destroy mission held its target weakly, losing a
    destroyed target that Java keeps.
- **The mercenary cheat after turn 300 (done later, Phase 6):** an AI at
  war hires mercenaries in Europe and sends them to seek and destroy:
  with fewer than three colonies, the weakest port of an enemy;
  otherwise an enemy settlement within 30 tiles of one of its colonies.
  Checked by `allWorkingLateWar`: five rounds of a game made for it
  (`LateWarGameMaker.java`: the units game at turn 301, a French colony
  given to the human, every computer European at war with the human,
  20,000 gold each, the cheat certain), against Java's recording.
  Skipping the cheat, or always searching near a colony, is caught.
  Two planted bugs are not, as this game can not show them: ties among
  the weakest ports, and the preference for enemies of like strength
  (each AI has one enemy).
- **Trade items valued (done later, Phase 6):** the European AI values
  every item of a trade as Java does (TradeItem.evaluateFor): colonies
  (invalid if no longer the giver's, or one an AI keeps), units (an AI
  with fewer than ten gives none), goods at market prices after tax,
  and inciting by strength against the victim, from the summary it last
  had (-1 without one, and Java's int cast when the ratio is 0).  Until
  then any such item was refused, so a trade with goods, a colony, a
  unit or inciting in it never went through.  Checked against Java
  (`TradeItemOracle.java`, `tradeitems.zip`, `TradeItemTests`): every
  pair of Europeans in six games, each kind given and received,
  inciting with and without a summary, and colonies lost before the
  answer.  Five bugs planted are caught.  `giftOfGoodsAccepted` plays a
  merchantman giving its furs to a French colony, which is accepted
  (refused before).
- **Planted bugs:** 8 of 22 caught. The four older every-AI games
  catch 2: the transport's destination bound and its cargo refill
  threshold. The units game adds 6: the escort's reach, the defensive
  zone size, buying a ship for a full dock, the dragoons needed, the
  privateer's greed, and the military units' order. Missed:
  - four can hardly ever show:
    - lowering the builder score by 100 cannot change the order it
      sorts units in (non-experts stay above experts);
    - the pioneer and rumour scores only scale every candidate;
    - the peace odds change only when the random number lands exactly
      on the threshold, 1 time in 100;
  - the others need situations none of these games reach: favouring
    early deliveries, the cargo retries, builders needed with no
    ports, the colony site's extra turns, the builder's transport
    priority, the defence weighting, the defender adjustment (used only
    when a defended colony is lost), the building range, the
    seek-and-destroy range, and the safest landing tile.
  Scores matter less than they seem: the map search stops expanding
  past the cost of the best goal it has found, so a unit weighs only
  targets about as near as the first. That is why scaling a score
  rarely changes the outcome, and why the privateer test needed a
  target right next to the colony.


**Step 4 status: done.** The REF fights as Java's does, the AI is
saved and loaded with the game, the engine's computer players are the
AI, and long games with computer players match Java's every round, the
Phase 3 milestone.
- **The REF's AI** (`REFAIPlayer.swift`): before its first turn it
  chooses where to land (the rebels' ports reachable by sea, scored
  with a little chance and sorted lowest first, as Java's natural
  order of the scores has it), sends its army there, two thirds at the
  first target, and its empty ships after the rebels' ships near the
  landings, or patrolling. Each turn it keeps enough carriers, sends
  its free army to attack nearby, defend or wait at a port, and loads
  those waiting onto carriers there for new attacks, before the
  European AI's missions for the rest. It garrisons thinly, values
  ports highly, leaves the rebels' units alone until it holds a
  colony, and has its own stances.
- **The server's part:** the REF's AI player is made when the REF is
  (its seed drawn then, as Java's makeAIPlayer does), the REF is
  launched once its AI has chosen (csLaunchREF: sailing in from the
  high seas, or appearing where it lands with teleportREF), and the
  intervention force arrives off a rebel port when the rebels have
  rung enough bells. A hook on InGameController (`initializeREF`) lets
  the server, below the AI, ask it.
- **The AI in saved games** (`AISaving.swift` and each AI class):
  every AI object is written in identifier order under `aiMain`, and
  read back with references made empty until their own elements come,
  as Java's makeAIObject does. Java's integrity checks are ported:
  objects failing them are dropped when saving and when loading, and
  those missing are made afresh. The save reader keeps the `aiMain`
  element for the AI to read once it is made. Java's quirks are kept:
  - a loaded unit's transport priority is its mission's, not as saved
    (the mission takes the unit, and with it the priority, before its
    element is read);
  - a loaded AI colony does not listen for its colony asking to be
    rearranged;
  - wishes not yet being carried are not saved, nor one-time or
    invalid missions, nor cargoes to be dumped;
  - plans are saved only if still sound, and pioneers only if wholly
    so.
  `ServerGame.finishLoading` does what Java's server does with a game
  it has read: the map's regions again, the unknown enemy, and the
  players sorted by rank (the natives, the computer Europeans, the
  human administrator last), which is the turn order from then on.
- **The engine:** `GameEngine` makes the AI for a new game, reads it
  from a saved game (or makes it afresh), passes the computer players
  what they are sent so they play their turns, and saves the AI with
  the game. A loaded game does not play on as the live one did, as the
  AI keeps more than it saves (Java's too), but every load of it plays
  the same.
- **Fixed on the way:** a remembered copy of a native settlement (a
  player's cached tile) is read as Java reads it, as a plain
  settlement, so setting its alarm does not work out its most hated
  player again, which lost it.
- **The oracle:** `AIOracle.java` gains `--reload-at k file.fsg` (save
  the game, AI and all, after round k, and load it back as Java's
  server does to play on) and `--declare` (the human declares
  independence at the start of the first round, through the message
  handler). `REFGameMaker.java` makes a game where the Dutch may
  declare, with a continental army to muster and the intervention
  force due after 100 bells. A fourth oracle patch keeps Java's river
  names in the rules' order: Java shuffles them with an unseeded
  generator, so a REF naming a region would not repeat.
- **Checked:**
  - the AI saved as Java's after five rounds of the new game and ten
    of the units game (cargoes, export goods, plans, wishes and most
    missions), the written `aiMain` the same as Java's;
  - Java's saves of those read back and played on, five and ten
    rounds, as Java's after loading;
  - the REF game for twenty rounds: the declaration, the REF's AI
    player and its landing, the fighting, colonies taken, and the
    intervention force;
  - sixty rounds of two new games (seeds 11 and 2), every computer
    player as Java's every round (95 seconds in a release build);
  - the engine's computer players as Java's for ten rounds of the new
    game, and its saved games loading and playing on alike.
  Tests/JavaOracle/ai.zip holds all sixteen AI recordings.
- **Limits:** Java's oracle can not play the REF game past twenty
  rounds: with every AI answering on one thread, the nested messages
  overflow the stack in round 21. The game's own integrity check on
  loading (Game.checkIntegrity) is now ported too; see "Status: the
  integrity check on loading".
- **Planted bugs:** 11 of 24 caught.
  - Saving and loading, 7 of 9: a value not saved, a loaded unit
    keeping its saved priority, loaded colonies listening, the players
    not sorted after loading, a cargo's tries not saved, a remembered
    settlement read as the server's, and the engine not saving the AI.
    Missed, as these games can not show them: saving pioneers that are
    only fixable (none are), and a wish read from its own element
    joining its colony (colonies come first by identifier and list
    their wishes, so Java's saves never take that path).
  - The REF, 4 of 15: its bonus for ports, its stance towards those at
    war with it, its AI's seed drawn when the REF is made, and how it
    lets defenders go. Missed: the order of its targets, their random
    twiddle, two thirds of the army to the first and the bonus for
    landing unseen (on its first turn the REF has no estimate of the
    rebels' strength, so it goes for one target, and the stealth pass
    sorts the targets again anyway), the time to sail in (moving a REF
    ship onto the high seas sets it to nought, so it can never show),
    how many may chase one unit, how far it seeks, its lesser interest
    in units, its minimum of carriers, the intervention force's search
    for open sea, and a reset in allocating transport. Most need a REF
    with several targets, or a rebel who moves; the human of these
    games only ends its turns.
## Phase 5: iOS user interface (replaces ~72k lines of Swing)

Prototyping can start after Phase 1. A read-only map viewer for a loaded
save is a good early demo.

- **Map: SwiftUI `Canvas` first.** Draw tiles in layers (terrain,
  transitions between terrain types, rivers, roads, resources, units,
  settlements, fog of war). Pinch to zoom, pan, tap to select, long-press
  for menus.
  - Start with the read-only map viewer in `Canvas`, with no other
    framework. It keeps the whole app in SwiftUI and is the simplest
    thing to try.
  - Do the obvious work by hand from the start: draw only the tiles on
    screen, load each image once with `context.resolve`, and keep the
    map drawing out of the views that change often (the selected unit,
    the info panel), so they don't make the map redraw.
  - Keep the drawing code separate from the screen code: the code that
    decides which tile layers to draw, in what order and where shouldn't
    import SwiftUI. Then moving to SpriteKit later only means
    rewriting the part that puts images on screen.
  - **When to switch:** measure on the oldest iPad to be supported, with
    the largest map size, while panning and zooming, and later with units
    moving and fog of war. If it can't hold 60 frames per second, move
    the map to SpriteKit inside a `SpriteView`. Metal is the fallback
    only if SpriteKit is also too slow. The other screens stay SwiftUI
    either way.
- **Screens in SwiftUI:** colony screen (drag colonists between buildings
  and fields), Europe/docks, the Continental Congress screen, reports, the
  diplomacy and trade screens, game setup, save/load.
- **Redesign for touch:** right-clicks become long-presses and context
  menus, the many small pop-up dialogs become sheets, and the unit action
  bar is sized for thumbs.
- **Hooks into the system:** the save folder (Files app and iCloud), a
  background save when the app is suspended, haptics, VoiceOver labels
  taken from the existing translated strings.

### 5a. How the interface is checked

The engine is checked against Java's recordings; the interface can not
be in the same way, as what matters is how it looks and feels. So:
- **What to draw is decided outside SwiftUI** (the `FreeColMap`
  module), as plain values: for each pass over the map, the image keys
  to draw, where, and whether dimmed. These are ported from Java's
  client (TileViewer, MapViewer, ImageLibrary) and tested like the
  engine, against what Java's own key builders and variation choices
  give for the same tiles.
- **How it looks is checked by eye**, in the iOS Simulator, with
  screenshots compared with Java's client on the same saved game.
- **Speed is measured** on the oldest iPad to be supported, as the map
  section above says.

### 5b. Steps

1. **A read-only map viewer:** an iOS app (`swift/FreeColApp`) that
   loads a saved game through the engine and shows the map as the
   human player sees it, with pan and zoom: base terrain with its
   variations, unexplored borders, fog of war, hills and mountains,
   forests, rivers, resources, rumours, settlements and the unit in
   front on each tile, in Java's order.
2. **The full map:** the transitions between terrain types (Java's
   masks), beaches and river mouths, animated water, forest corners,
   roads (RoadPainter), territorial borders, settlement chips and
   labels, and unit chips.
3. **Playing on the map:** selecting units, moving them (paths and the
   goto cursor), the unit actions, and ending the turn, with the
   engine's events shown; a new game from the setup screen.
4. **The colony screen:** buildings and fields, dragging colonists,
   production, the build queue and the warehouse.
5. **Europe:** the docks, the market, recruiting, training and buying.
6. **The other screens:** the Continental Congress, reports,
   diplomacy and trade with natives and Europeans, the monarch's
   messages, and save and load.
7. **Touch and the system:** long presses and context menus, sheets,
   the save folder in Files and iCloud, saving when suspended,
   haptics and VoiceOver.
8. **Speed:** measure on the oldest iPad; move the map to SpriteKit
   only if Canvas can not hold 60 frames per second.

**Step 1 status: done.** The app shows a saved game's map as the human
player sees it, with pan and pinch to zoom.
- **`FreeColMap`** (a new module, no UI code): `MapScene.plan` turns a
  snapshot into what to draw, pass by pass in Java's order (base
  terrain, fog, the edges of unexplored land, tile items and
  settlements, units, what is above tiles), each an image key and
  variation with where it goes on its tile. Java's key builders are
  ported (terrain, borders, overlays, forests cut for rivers,
  settlements by size, stockade and nation, units by role, ethnicity
  and nation), as are its variation choices: sized images take a
  variation by the tile's seed (x * 6841 + y * 7919), or by 0 where
  none is given, and scaled images are always the first. Tile items
  are drawn in z-index order around the hills and forests, and the
  unit in front is the one with the most moves left, active ones
  first, none on a settlement.
- **The snapshots** carry what picks the images: whether a tile is
  land and forested, its finished items with their z-indexes, its
  settlement as seen (type, size shown, stockade, mission, nation),
  each unit's ethnicity, and each player's nation key.
- **The app** (`swift/FreeColApp.swiftpm`) is a Swift Playgrounds
  style app package, which xcodebuild builds as it is (scheme
  `FreeColApp`): the game's data and the test saved games are linked
  folders copied into it. It loads a saved game through `GameEngine`,
  finds images as Java's client does (the base data, then the default
  rules'), and draws the tiles on screen with `Canvas`.
- **Checked:** `MapImageOracle.java` records, for four players' views
  of two saved games, the images Java's client would draw on each
  tile, by its own key builders (or by reflection) and variation
  choices; `MapSceneTests` plans the same views and matches every
  tile, and every image the plan names exists. A wrong variation seed
  planted in the planner is caught. The app was seen working in the
  iPad simulator.
- **Simplified until step 2:** water and rivers are drawn with their
  plain images (Java draws them animated, rivers made from masks), and
  roads, transitions, beaches, borders, chips and labels are not drawn.

**Step 2 status: done.** The map is drawn as Java's client draws it,
with the client's default options.
- **The planner** adds what Java makes from other images, each named
  by the key Java caches it under: the transitions between terrains
  (masks, nice corners from normal quality, mask variations from
  high), beaches, river mouths and rivers, animated by the tick where
  Java animates them; forest corners (high quality); roads, as the
  paths RoadPainter draws; region and country borders (opaque under
  the items, translucent over them); a colony's number of colonists
  in its production bonus colour (italic if it would take more); a
  native settlement's chips (capital or not, the mission, and, once
  met, its alarm); each unit's occupation chip, a line for each unit
  with it and its hitpoints; and settlement names under them.
- **The snapshots** carry the rest: the settlement's name as the
  player knows it, its owner's colour, the colony's bonus, the
  missionary, the alarm (whom it hates most only once scouted or
  visited, as Java's client is told), the units on a tile, and each
  unit's occupation letter and maximum hitpoints.
- **The app** draws composites from their pictures (masked, layered,
  enlarged), paths, chips and edged text; it animates water at Java's
  125 milliseconds a frame.
- **Checked:** `MapLayerOracle.java` runs Java's own TileViewer and
  MapViewer drawing code on the player's copy of the game (as the
  server sends it) and records each image asked of the image cache,
  the shapes drawn, and, through a patched ImageLibrary, each chip's
  and string's text, colours and font, place and size. Nine views of
  four saved games (three with other graphics options, one with
  borders) match pass by pass. Chips and text are placed by Java's
  sizes, as their widths depend on Java's fonts. Planted bugs (a
  swapped transition order, a wrong mask variation, one stack line
  short, a label not nudged, the alarm text swapped, the colony number
  not italic) are caught.
- **Not checked:** what composites look like inside (alphas and
  compositing are only seen by eye). The modern label style is not
  drawn yet.
- **Later:** a purpose-built game (`MarksGameMaker.java`) adds a
  fortified unit on open land and hurt ships at sea, alone and in
  company, as a tenth view; the grey chip and the hitpoint bar match
  Java's, and a fortified chip not greyed or a bar a pixel short are
  caught.

**Step 3 status: done.** The player plays on the map: starts a new
game from the setup screen (or the sample game), moves units, sends
them by goto, uses the unit actions, and ends the turn.
- **The player's copy of the game** (`PlayerView`, in the engine): as
  Java's client does, the client's decisions are made on the game as
  the server sends it to the player (written for the player, read back
  as a game of its own), read afresh after each command. On it: the
  order units are offered in (Player.getNextActiveUnit, kept by
  identifier across copies), what a move each way would do, the paths
  (to the destination, to Europe, and the goto cursor's, which is none
  to an unexplored tile or one the unit can not legally move to
  directly), the unit actions open (the map controls' buttons), the
  warnings before founding a colony (Tile.getBuildColonyWarnings), and
  the odds the pre-combat dialog shows.
- **The client controller** (`PlayController`, a port of the map part
  of Java's client InGameController): moving a unit (by its move type:
  moving, the high seas and sailing to Europe, rumours and mounds,
  attacking, embarking and disembarking, learning from natives, and the
  messages for moves that can not be made), going to a destination and
  following the path turn by turn, the goto orders when no unit is left
  to move, sentry, fortify, skip and wait, improving a tile (claiming
  it first, bought or taken), founding or joining a colony (the
  warnings, the name, the claim), disbanding, clearing orders, and
  ending the turn (asking while units still wait, skipping those that
  could move, the goto orders first). Each question Java's GUI asks is
  returned to the interface; asking again with the answer goes on.
  `GameEngine.play` runs it; the engine also passes on what the server
  asks the player (naming the new land and regions, first contact with
  natives).
- **The map** draws the active unit in front with Java's blinking
  cursor on it, and the path being chosen or followed (green this
  turn, yellow with the turns after).
- **The app** has a setup screen (name, rules, difficulty), the turn
  and end turn, the unit panel (a pad for the eight directions and the
  unit actions), taps to select units and move next door, goto by two
  taps, and alerts for questions, requests and messages.
- **Checked:** `PlayOracle.java` records, on the player's copy of
  eight views of six saved games, the order Java's client offers units
  in, each unit's move types, unit actions, destination and Europe
  paths, and the goto paths to every tile within five, the colony
  warnings, claim reasons and land prices, and the attacks' offence,
  defence and odds; `PlayerViewTests` matches them all. This found a
  bug in the model: on a client's copy, a tile with a type is explored
  (Tile.isExploredBy), which paths to Europe need. Planted bugs (the
  units offered in reverse, gotos to unexplored tiles, a colony
  warning's threshold, fortify allowed as sentry is) are caught.
  `PlayTests` plays a new game's first turns through the controller:
  the ships sailing west to land by goto, the colonists landing (all
  of them, by the disembark question), naming the new land, founding a
  colony after its warnings and name, and ending turns. The app was
  seen working in the iPad simulator.
- **Not checked against Java:** the controller's flows themselves
  (which questions in which order, and what follows the answers) are a
  port tested by playing, as Java's client can not run without its
  server; the path and cursor drawings are checked by eye.
- **Not done yet:** dealing with settlements on entering them
  (scouting, missionaries, trade, foreign colonies, attacking or
  demanding tribute) comes with those screens (step 6), as do the
  server's other questions (founding fathers, the monarch, native
  demands, diplomacy, loot, the Fountain of Youth); trade routes,
  autoloading and the colony panel (step 4). Java's choice of the
  unit in front against an active offensive unit (its defender) is not
  made. The player's copy is read whole after each command (about
  0.13 s on a 40 by 100 map on a Mac); applying the server's updates
  to it, as Java's client does, is left for the speed work (step 8).

**Step 4 status: done.** A colony opens from the map (tapping it,
or as Java opens it, on arriving at or founding it) and shows what
Java's colony panel shows; colonists are dragged between its tiles,
buildings and the outside, and the build queue is edited.
- **The colony screen** (`ColonyView`, in the engine, made on the
  player's copy of the game): the population (rebels, royalists, the
  production bonus and the change in size that would move it); the
  buildings in the panel's order (shuffled by the colony's place, as
  Java's BuildingsPanel lays them out), each with its workers and the
  production BuildingPanel shows (amount and most, cut to the
  warehouse where the building avoids excess, and upkeep); the tiles
  with what each worker makes and the centre's production; net
  production; the warehouse; what is being built with the goods it
  needs, held and made; the queue; the buildings and units the build
  queue panel offers, each with its lock reasons (coastal, population,
  limits, missing abilities from the colony or the queue, the upgrade
  path); and, for each colonist in or outside the colony, each work
  place's no-add reason, the work it would do there, and the claim
  reason for a tile the colony does not own.
- **The colony controller** (an extension of `PlayController`):
  putting a colonist to work on a tile (claiming it first, then
  saying if another tile would make more) or in a building, at the
  work the place suits; changing work; putting a colonist outside
  (not if the colony would lose what it needs, and asking before
  giving up teaching or learning); setting the build queue; and,
  after each, setting colonists to the work their places suit
  (ColonyPanel.updateProduction).
- **The app** shows the colony full screen: its tiles drawn from the
  map with the workers and what they make, the buildings with their
  pictures, workers and production, the construction and net
  production, the colonists outside and ships in port, and the
  warehouse; colonists are dragged onto tiles, buildings or outside,
  and the build queue is a list to add to, reorder and clear, the
  locked choices with Java's reasons.
- **Checked:** `ColonyOracle.java` records what Java's panel shows
  and decides for every colony in eight views of six saved games
  (twenty-three colonies of four nations, one made for it:
  `ColonyPanelGameMaker.java` adds an inland colony beside native
  land, whose docks are locked, and fills every Dutch warehouse with
  horses); `ColonyViewTests` matches them all. Planted bugs (the
  buildings shuffled by another seed, a work place's work not chosen)
  are caught. `ColonyPlayTests` works a colony through the engine:
  a colonist to a tile, out of the colony and back into a building,
  a change of work, and a new build queue. The app was seen working
  in the iPad simulator, a colonist dragged into a building.
- **Not checked:** two of the panel's rules never apply under the
  rules as they are (no building is coastal only, and the model
  already keeps a building that avoids excess from making more than
  the warehouse holds), so planting bugs in them is not caught. The
  flows are tested by playing, not against Java.
- **Not done yet:** loading and unloading ships in port and arming
  colonists with goods (dragging goods), the export settings,
  paying for a building, and choosing a colonist's work from a menu;
  teaching is shown but not arranged. Europe's screen is step 5.
  (Loading ships in port and arming colonists came with step 5.)

**Step 5 status: done.** Europe opens from the top bar and shows what
Java's Europe panel shows: the ships in port with their cargo, the
docks, the market, recruiting, training and buying, and the ships at
sea. Goods are dragged between the market and ships, units between
the docks and ships, and ships sail from a menu; the same ship cards
and goods drags load and unload ships in a colony's port, and a
colonist's menu (in Europe or a colony) changes its role.
- **The Europe screen** (`EuropeView`, in the engine, made on the
  player's copy of the game): recruiting (the price, the turns until
  the next emigrant, the three waiting, and whether the player can
  pay, as RecruitPanel shows them); the units trained and bought,
  cheapest first, with whether the player can pay (NewUnitPanel); the
  market's sale and purchase prices, boycotts and arrears
  (MarketLabel); the docks, the ships in port, and those sailing to
  Europe and America (DestinationPanel); and for each ship in port
  its cargo, what a drag from the market would load of each goods
  (as much as fits, a hold at most) and at what price, and who could
  board. And the role changes the unit menu offers a unit in Europe
  or a colony (QuickActionMenu.addRoleItems): each role at the most
  the player can pay for, the price or income, and the menu's text.
- **The Europe controller** (an extension of `PlayController`):
  recruiting, training and buying (refused with Java's notice when the
  player can not pay); buying goods onto a ship, and loading from a
  colony or another ship; selling, with Java's boycott question (pay
  the arrears, asking again, or dump the goods); paying arrears;
  boarding and leaving ships; unloading everything; sailing, asking
  first if colonists would be left on the docks with room aboard; and
  changing roles, buying or selling the equipment in Europe or taking
  it from the colony.
- **Checked:** `EuropeOracle.java` records what Java's Europe panel
  and unit menu show for six views of five saved games, one made for
  it (`EuropeGameMaker.java`: some gold, so some purchases are
  affordable and some not, units of several roles on the docks, two
  ships in port, one full, and ships at sea both ways); `EuropeViewTests`
  matches them all, roles for every unit in Europe and the colonies
  included. Planted bugs (the recruiting turns a turn short, loads not
  capped at a hold, units offered in the rules' order not by price,
  roles not at the most the player can pay for) are caught.
  `EuropePlayTests` buys and sells (a boycott asked about and paid),
  recruits, trains (and is refused one too dear), boards and leaves a
  ship, arms a colonist and sails; `ColonyPlayTests` loads and unloads
  a ship in a colony's port and equips a colonist with the colony's
  tools. The app was seen working in the iPad simulator: the furs
  dragged to the market, the boycott question and the arrears paid.
- **Not checked against Java:** the flows, and where a ship may sail:
  the app offers the New World and the player's ports, where Java's
  destination dialog lists every reachable destination with its
  turns. The partial drags (some of a hold, with a modifier key) are
  not offered.
- **Not done yet:** Brewster's choice of recruit, the Fountain of
  Youth, and the monarch's mercenaries (with the monarch's messages,
  step 6); trade routes.
  (All of these came with step 6.)

**Step 6 is done in two parts**, both done: the first, the server's
questions, entering settlements, the Continental Congress and
reports, and save and load; the second, trading with natives and
negotiating with Europeans (with tribute from Europeans, spying, and
trade at settlements).

**Step 6, first part, status: done.**
- **The server's questions** reach the player as requests, each with
  the text and choices Java's dialog shows, and are answered by one
  call (`GameEngine.respond`) that sends the command the request
  names: the monarch (a tax raise or mercenaries to accept or refuse,
  or news), the choice of the next founding father, emigrants chosen
  from the three waiting (the Fountain of Youth's several, or, at the
  start of a turn with Brewster, one, unless all three are alike),
  natives' demands of a colony, loot from a beaten ship, and the
  price of inciting natives. What a scout hears from a chief is told.
- **Entering settlements** (`SettlementController`): a scout at a
  native settlement is greeted as Java's dialog greets it (the
  alarm, the nation and its number of settlements, the skill taught
  and the goods wanted) and chooses to speak, demand tribute or
  attack; a missionary establishes a mission, denounces another's or
  incites the natives against an enemy, for a price asked in turn; an
  armed unit demands tribute (after Java's warning, by the nation's
  strength, stance and mood) or attacks; a scout at a foreign colony
  may attack (negotiating and spying came with the second part).
- **The Continental Congress and reports** (`ReportView`): the father
  being recruited, the liberty towards him and its cost, and every
  father's state (elected in a turn, recruiting or available);
  religion (immigration needed, held and made, and the colonies with
  churches); and the military and naval reports (the forces by type
  and role, most first, the REF's, and the units by where they are,
  colonies by name, then Europe, then the rest).
- **Save and load:** games are saved in the app's documents and
  listed on the setup screen to load.  (They only reached the Files
  app with step 7, which added the keys that needs.)
- **Checked:** `PlayOracle.java` now also records, for each
  settlement a unit could enter, the question Java's GUI asks (text
  and choices) and its tribute warning; `PlayerViewTests` matches all
  of them in eight views (scouts, missionaries establishing and
  denouncing, armed units and scouts at colonies).
  `ReportOracle.java` records the reports for six views (one game,
  `EuropeGameMaker`'s, now has fathers elected and one recruiting);
  `ReportViewTests` matches them. Planted bugs (a happy settlement's
  tribute warning taken as content's, a greeting counting one
  settlement more, elected fathers shown as not elected, Europe
  listed before the colonies) are caught. `RequestTests` sends each
  of the server's questions through the engine (by a test-only hook
  that runs a server action on the player) and answers it: a tax
  raise accepted, news from the monarch, a father chosen, two
  Fountain of Youth emigrants, Brewster's emigrant at the start of a
  turn, natives' demand for food met, and loot taken.
  `SettlementPlayTests` has a scout speak with a chief, a missionary
  found a mission and a soldier demand tribute. The app was seen
  working in the iPad simulator: the reports, and a game saved,
  listed and loaded.
- **Fixed on the way:** the pre-combat odds now only ask for the
  powers of a real attack, where Swift stopped dead on what Java
  throws for (a combat that is neither an attack on a unit nor on a
  settlement).
- **Not checked against Java:** the flows themselves, and the other
  reports Java has (colonies, labour, trade, natives, history,
  exploration, foreign affairs, requirements, production, cargo, high
  scores), which are not done yet.

**Step 6, second part, status: done.**
- **Trading with natives** (`TradeController`, `TradeView`): a laden
  carrier entering a native settlement opens a trade, which the
  natives' AI answers; each answer reaches the player as a request
  with what Java's client shows (`NativeTradeScreen`): the natives'
  words (the welcome, or goods bought, sold or given, or refused),
  buying, selling and giving as they still may, the goods for sale
  (the best three, as Java's client limits them), the player's goods
  they would buy, each with Java's question, price and European
  price, and, after haggling, the goods at the new price. The player
  buys, sells or gives at the price or haggles, or closes the trade;
  a trade with nothing left to do is closed, as Java's is, and the
  natives' refusals (hostile, nothing to sell, done haggling) are
  told.
- **Negotiating with Europeans:** a scout negotiating with a colony
  (not the REF's), a laden carrier trading with one, and the server's
  proposals (a peace at first contact, the computer players' offers
  and counter-offers) reach the player as a negotiation; the engine
  shows it as Java's NegotiationDialog does (`NegotiationScreen`) for
  what is on the table: the title and comment, the gold either side
  has (the other's by its nation summary), and by the context the
  stances to choose, the colonies, goods and units either side could
  give (less those on the table), and the nations to incite, with the
  agreement summed up in words (goods with their European prices) and
  the answers Java offers (accepting only an agreement sent before
  and unchanged, no cancelling at first contact). The answer is sent
  as the agreement, made on the player's copy of the game; the other
  side's acceptance or refusal is told, a counter-offer shown again.
  Tribute from a European colony asks how much (Java's question, by
  the strength and wealth of the other) and sends a peace for the
  gold. A scout spying on a colony is shown its panel (the server's
  `spySettlement` command, ported now).
- **Checked:** `TradeOracle.java` records, for the natives game's
  laden wagon trains, the trade as Java's server opens it and Java's
  native AI answers it, and what Java's client shows of it; and for
  the diplomacy game, the negotiation dialog for a scout's and a
  merchantman's negotiation, for counter-offers with gold, a colony,
  a stance, goods and a unit on the table, and for first contact,
  and the tribute question. `TradeViewTests` matches them all,
  through the engine (the natives' prices from the Swift AI).
  Planted bugs (the goods for sale limited to one, no alliance
  offered at peace, goods on the table not taken off the panel, the
  summary's "in return for" missing, the wrong wealth in the tribute
  question) are caught. `TradePlayTests` sells, buys, gives and
  haggles, closes a trade with nothing left to do, negotiates gold
  for nothing (accepted), cancels a negotiation, makes peace at first
  contact, offers furs for gold (refused), demands tribute (paid),
  accepts a French offer received, and spies on a colony; planted
  bugs in the flows (an acceptance sent as a proposal, haggling at
  the same price, tribute paid the wrong way, a finished trade left
  open) are caught. The app was seen working in the iPad simulator:
  a sale to the Aztecs, and an alliance proposed to and accepted by
  the French.
- **Not checked against Java:** the flows themselves, and natives'
  answers other than opening (haggling depends on the AI's random
  numbers, checked with it in Phase 4). Where Java's goods panel
  takes goods off its list again each time it is updated, the engine
  takes them off once.

**Step 6, what was left over, status: done.**
- **Destinations** (`DestinationView`): where a unit can be sent is
  Java's destination dialog, by the same path search: Europe or the
  map, the player's settlements, and others' it has contacted, with
  turns and what is of interest there (a mission, sale prices, skills,
  war), in its three orders. Ships in Europe sail by it, and "Send to"
  offers it for any unit on the map.
- **The other reports** (`AdvisorReports`): cargo, colonies (Java's
  classic layout), labour, trade, production, requirements, education,
  natives, foreign affairs, exploration and history. The compact
  colony and labour reports are not ported, since they lay out the same
  facts; high scores wait for Phase 6, and the app already shows the
  turn's messages.
- **Trade routes** (`TradeController`, and the server's commands, new
  in `TradeRouteCommands`): routes are made, renamed, given stops and
  cargo, refused by Java's checks, given to a unit or taken away, and
  deleted; going to orders follow them first, unloading, loading,
  moving and finding the next stop with work, as Java's client does,
  with its question when a warehouse would overflow. Java's summary of
  each unit's activity is off by default there, and not offered here.
- **The monarch's mercenaries** needed nothing new: they already come
  as the monarch's request. A test now shows them accepted and paid for.
- **Checked:** `DestinationOracle.java` records the destinations of
  every unit in four games, and `AdvisorOracle.java` the reports in
  eight, one for exploration and history; `DestinationViewTests` and
  `AdvisorReportTests` match them. Planted bugs (mission mark, a
  turn short, reversed exploration order, capital mark, warehouse
  waste, missing experts, the cargo filter) are caught.
  `TradeRoutePlayTests` makes and refuses routes, sends a ship from
  port to port until its sugar is delivered, and clears a route;
  routes that do not load or do not unload are caught. The app was
  seen in the iPad simulator: destinations, a new route in the editor
  and the report menu.
- **Not checked against Java:** following routes (only by play tests
  in Swift, with their default options), and the app's route
  screens beyond opening them. Java's production report keeps
  buildings in a hash set; here they are in the rules' order, and the
  labour report's other places are by identifier.

**Step 7 status: done, but for what needs a device or a signing team.**
- **Long presses and context menus:** a long press on the map opens
  Java's tile menu (`TileMenuView`, TilePopup) in a sheet: attacking
  with the odds or going to the tile, the active unit's actions,
  the colony and renaming it, the settlement, the tile, and the units
  with what they carry.  Reading about a tile or a native settlement
  shows Java's panels (TilePanel, IndianSettlementPanel; see Phase 6).
- **Files and sharing:** the app's documents are now open to the Files
  app, saved games can be shared, deleted and imported, which reaches
  iCloud Drive through the system's pickers.
- **Saving when suspended:** going to the background saves "Autosave",
  in the time the system allows.  Answers awaited from the player, such
  as a trade under way, are not saved, as in Java.
- **Haptics and VoiceOver:** haptics for fights, warnings, a new turn
  and a change of unit.  VoiceOver reads the colonies and the player's
  units on the map, with the tile menu as an action, goods and prices,
  and announces messages and notices.
- **Checked:** `TileMenuOracle.java` records the menus for every unit
  on the map and the tiles round it in four games, and `TileMenuTests`
  matches them; planted bugs (no fortify, no attack, activating all
  miscounted) are caught.  In the iPad simulator: a long press, the
  Info.plist keys, an autosave written on going home and loaded after
  the app was ended.
- **Without dragging:** everything a drag does also has a context menu,
  by a long press or VoiceOver's actions: colonists work in a building
  or on a tile, go outside or board a ship; goods load from a warehouse
  or the market, and unload or sell from a ship; units board and leave.
- **Seen in the iPad simulator as well:** a save shared to Files, the
  app's folder in the Files picker with iCloud Drive offered beside it,
  a save deleted and imported back; a colony renamed from the tile menu;
  and the menus: put to work, load, unload, board, buy, sell and leave.
- **Not done:** an iCloud container of the app's own, syncing by itself.
  It needs a signing team and an entitlement, and the app package's
  manifest API has no way to declare one, so it needs a regular Xcode
  project.  iCloud Drive is reachable by the pickers until then.
- **Not checked:** haptics and VoiceOver, including whether VoiceOver
  offers the menus, which need a device; saving to iCloud Drive itself,
  which needs an account.  Importing refuses all but `.fsg` files;
  that refusal was not tried.

## Phase 6: Polish and release

- Sound and music (`common/sound` → AVFoundation), all translations, high
  scores, the tutorial.
- Performance on large maps (profile pathfinding and AI turns on older
  iPads).  This is also Phase 5 step 8, which stays open: there is no
  iPad to measure on.
- A macOS version (below).
- Optional: mods, Game Center.
- Release: depends on the license decision from Phase 0.

### Status: the turn report and high scores

- **Turn report** (ReportTurnPanel, F11): the turn's messages in the order
  they came, as Java's options group them by default (not at all), each
  opening the colony, Europe or unit it is about.  The messages shown,
  here and on the map, leave out what Java's client options hide by
  default (goods movement), checked against `data/base/client-options.xml`.
  Java's client also drops DEFAULT messages, as their option name is
  empty and reading it throws; that looks like a bug, and they are shown.
- **High scores** (HighScore): the table of the best ten, the levels, the
  file and the report, checked against Java (`HighScoreOracle.java`,
  `highscores.zip`):
  - 32 entries from four games, with scores at each level's boundary, a
    negative one and ties, and the table after each;
  - Java's file read back, and the report panel's rows;
  - where Java's checkHighScore places 16 made-up scores in made-up
    tables (full and part full, ties, a game twice, the null UUID).
  Four bugs planted are caught: the level boundaries, a game's equal
  score replacing its old one, an equal score taking a full table's last
  place, and the null UUID taken for a game.  A score is recorded when a
  human wins (the server's "not yet ported" there is gone) and on
  retiring (Java's Retire, in the Game menus, which asks first, ends the
  game and shows the table with "You achieved a new high score!" or not).
  The report is the last of the reports tabs (Java gives it no key).
  The file is `HighScores.xml` in the app's Application Support.
  Retiring was seen in the iPad simulator.
- **Not seen:** the turn report with messages in it, as the turn tried
  brought none.  (The turn's messages were being lost: see the end of
  the game, below.)

### Status: the end of the game

- **Victory** (the client's gameEndedHandler, VictoryDialog): when the
  server says the human player has won, the app shows "You are
  victorious!" with Java's picture (`image.flavor.Victory`), whether the
  score earned a place in the high scores, and the table.  Java shows the
  high scores and then the dialog; here they share one screen.  Continue
  Playing sends Java's `continue` message, and the server
  (continuePlaying) turns off the three victory conditions, so the game
  does not end again; it is refused, silently as in Java, to a player
  that has not won.  Quit leaves the game for the setup screen, as
  Java's newGame does.  Without either, the game ends again every turn,
  as in Java.
- **Defeat** (setDead, enterRevengeMode): a human player with nothing
  left is told so and offered Java's revenge mode or Quit.  Revenge
  (`GameEndCommands.swift`) brings it back as the undead: a ship of the
  undead off its entry tile with an undead army aboard, at war with
  everyone it had met, and its turn.  The undead beaten again are only
  told so, as Java lets them go without asking.
- **Fixed on the way:** with the human player dead, the computer
  players' turns never ended.  Here each AI ends its turn inside the
  last one's, and with no human turn to stop them the nesting overflowed
  the stack.  Java's AIs answer on their own threads.  The computer
  players now wait while the human player chooses, as Java's
  single-player dialog makes the game wait.
- **Checked** (`GameEndTests`), from Java's code, not a recording: a win
  with and without a high score, playing on (no second win, no second
  score), playing on refused without a win, defeat, revenge (the units,
  the player's type, war with those met, the turn) and a second defeat.
  Four bugs planted are caught: a victory condition left on after
  playing on, revenge offered to the undead, no war on those met, and
  the player not made undead.
- **Fixed on the way, too: the other players' turns reached the app.**
  Ending a turn from the map (the play action, which asks about units
  still waiting) threw away everything the player was sent while the
  others played: the victory itself, a first meeting with natives, the
  Continental Congress, and the turn's messages.  Only a turn ended
  through `endTurn` directly kept them.  `victoryWhenPlayEndsTheTurn`
  checks it, and the old code fails it.  This is likely why the turn
  report was seen empty.
- **Seen in the iPad simulator**, from saves made by a test: the turn's
  messages and a Sioux meeting after ending the turn, then "You are
  victorious!" with the picture, "You achieved a new high score!" and
  the table; Continue Playing closes it and play goes on.  Defeat shows
  Java's text with Enter Revenge Mode and Quit, and revenge brings the
  player back with The Flying Dutchman, its turn begun.  Quit itself
  and the Mac were not tried.

### Status: tile and settlement panels

- **Tile panel** (TilePanel): from the tile menu, the tile's name and
  place, region, owner, owning settlement, defence bonus (when there is
  one), movement cost, and what a free colonist could make there, with
  the expert's amount after a slash when more.  Java keeps one label
  across the goods, so a goods with an expert bonus but nothing of its
  own changes the label before it; that is kept.
- **Native settlement panel** (IndianSettlementPanel): its name, nation,
  capital, tension and "$" if worth scouting; the missionary; the skill
  taught; the nation most hated; the goods wanted, with the last sale.
- **Checked** against Java (`PanelOracle.java`, `panels.zip`,
  `PanelTests`): 724 tiles round the human player's units in five games,
  and every native settlement on an explored tile as each European
  player sees it (three visited, by computer players).  Four of six
  bugs planted are caught (the shared label, defence always shown, no
  "$", most hated by visit).  Two can not show: the first expert for a
  goods rather than the last (these rules have one expert per goods),
  and the skill shown before a visit (a player's copy does not have it
  until then).
- **Seen in the iPad simulator:** Tetonwan's panel and its tile's, from
  the tile menu, with Java's text.

### Status: custom difficulty

- **What Java offers:** a sixth difficulty level, "Custom", whose
  settings can be changed before a game (NewPanel's "Edit difficulty",
  DifficultyDialog); the other five can only be shown ("Show
  difficulty").
- **Now in the setup screen:** Custom is among the levels, and the
  Options section has "Edit difficulty" or "Show difficulty".  It opens
  the level's six groups (immigration, natives, monarch, government,
  other, AI cheating) with every kind of setting Java shows:
  - numbers, checks, ranges and percentages, as the game options are;
  - choices from a list (string options), such as building on native
    land;
  - unit lists (ListOptionUI): the REF, the intervention force, the
    mercenaries, the war support force and the immigrants.  Each member
    is a number of units of a type in a role; it can be changed, removed
    or moved, and members added from the list's template.  A type or
    role with one choice is fixed, as in Java, and the roles offered are
    those the type may take.
- **How a game gets them:** the settings go to `GameEngine(newGame:)`
  as `difficultyOptions`, used only if the level may be edited.  A unit
  list's members are copies of those they came from or of the template,
  as Java's ListOptionUI makes them (`Specification.setOption`).
- **Saved settings:** "Save these settings" keeps the custom level's
  settings with the rest.  Java keeps them only until it quits, unless
  saved to a file.
- **A Java quirk kept:** each European player's monarch adds a member
  of the REF list that repeats a type and role into the list's own
  units, so with 5 artillery added after the 30, the four kings get 35,
  40, 45 and 50.  Swift's does the same.
- **Checked against Java:** MapGenOracle records a fifth new game, on
  the custom level, with a number, a check, a choice, a range, a
  percentage, the immigrants (two added) and the REF (reordered, men of
  war removed, artillery added) changed.  `NewGameSetupTests` starts the
  same game through the engine and compares the saved game, the
  generator's state after it, and the level's settings as written:
  they match.  `difficultyLevels` checks the levels, what may be edited,
  the unit lists' choices, and that everything is named.
- **Planted bugs:** four of seven were caught (choices ignored, members
  added from the template ignored, members not copied, the settings not
  applied).  Three can not show:
  - reusing a member already taken for a second one with its id (ids in
    a list are unique);
  - offering every role, not just those a type may take, and the same
    for types that can not be equipped: with these rules every role
    offered is one the type may take.
- **Seen in the iPad simulator:** Custom chosen, Edit difficulty
  opened, the REF's infantry raised to 61, the men of war removed and 1
  artillery added; the game's military report then showed 61 infantry,
  30 cavalry and 31 artillery.

### Status: the integrity check on loading

- **What Java does:** its server checks every game it loads
  (Game.checkIntegrity, with fixing), logs what it found and fixed, and
  plays on whatever the result.  Only its command-line savegame check
  reports the result.
- **Ported:** the checks of the game (objects referred to but never
  read are dropped), the map and its tiles (a land tile leading to
  Europe), tile items (rivers connecting to land with no river, rivers
  with no connections, finished roads' styles, resources and rumours
  without a type), settlements without an owner, colony build and
  population queues, units (no role, a destination never read,
  improving nothing), and players' trade routes (dropped if they fail).
  `Integrity` and `IntegrityLog` are in FreeColCore; the AI's check
  uses the same `Integrity`.
- **When:** `GameEngine(loading:)` runs it with fixing before the rest
  of loading, as Java's loadGame does, and keeps the result and the
  problems (`loadIntegrity`, `loadProblems`).  Like Java's game, the
  app shows nothing.
- **Java quirks kept:** the queue item after one removed is not
  checked; and fixing a failure (a broken river removed) leaves the
  result failed, since Java's fix() only turns good into fixed.
- **Checked against Java** (`IntegrityOracle.java`, `integrity.zip`,
  `IntegrityTests`): the economy game, and a copy damaged eleven ways by
  `swift/scripts/make-damaged-game.py` (three rivers, a road, a land tile
  leading to Europe, a unit improving nothing, a destination never read,
  two queues, a trade route left with one stop).  Without fixing and
  with fixing, the results and problem lines match, and the fixed games
  as saved match.  The undamaged economy game fails too: one colony
  queues docks it can not build, which Java's server removes on loading.
- **One difference:** a destination never read.  Java keeps a
  placeholder for it, which the check drops while clearing the
  destination.  Swift's reference to it is weak, so the placeholder is
  gone as soon as it is read, with the destination.  The game is left
  the same, but Java's two lines about it have no counterpart.
- **Planted bugs:** eight of eight caught (the land tile kept leading to
  Europe, rivers' connections back ignored, roads not redone, failed
  items kept, the queue item after a removal checked, an improving unit
  kept, a bad trade route kept, fixing clearing a failure).
- **Not shown:** trade route problems are written with the message's
  text, without its values (the goods named in "always present").

### Status: release items

- **Ogg files:** the app bundled the data's 39 Ogg files (about 100 MB of
  its 260) though iOS can not play them.  The app package can not leave
  part of a copied folder out (Xcode copies the data folder whole, and
  the manifest's `exclude` does not reach inside it), so:
  - **freecol-ios has no Ogg files:** they were deleted from its `data`
    folder.  freecol-git keeps them, for Java and for
    `swift/scripts/convert-audio.sh`, which makes the AAC copies.  An app
    built from freecol-ios is 160 MB; one built from freecol-git still
    260 MB.
  - **Finding the sounds:** `IOSFormats.convertedAudioRoot` names a
    folder of converted sounds by their path from a resources folder.
    The app sets it to its `audio` folder at launch.  A sound whose Ogg
    file is missing is then found there (the AAC file for a file, the
    same folder for a playlist, also when the data's folder is still
    there with no sounds in it, as the music folder is for its README);
    the mappings still name Java's files.
  - **Tests:** where the data has no Ogg files, the resource and sound
    tests set it to the app's audio folder, and the comparison with
    Java's mappings names a converted file by the Ogg file it replaces,
    so it stays exact.  New tests: `oggFilesLeftOut` (a file, a
    playlist and a missing sound without the Ogg files) and
    `appAudioCoversTheData` (every sound of the data has its converted
    file).
  - **Checked:** in freecol-git (Ogg files present) the resource and
    sound tests.  In freecol-ios (none) the full suite first found the
    music playlist empty (its folder kept for the README); with that
    fixed, the resource and sound tests pass there, and the other 523
    tests had passed.  The app built from freecol-ios starts, with no
    Ogg files in it; its sound was not listened to.
- **Signing and the iCloud container:** not done.  Both need a paid
  Apple Developer team, and the iCloud container also needs registering
  there and a regular Xcode project (the app package can not declare the
  entitlement).  Until then the Mac app is signed to run locally, and
  saves reach iCloud Drive through the Files pickers.

### Status: the tutorial

- **What Java has:** no separate tutorial, but four tutorial texts,
  shown while the client option "Tutorial messages" (guiShowTutorial)
  is on, as it is by default:
  - **At the start:** when a game begins on its first turn, which way to
    sail (east or west of the map's middle), as a tutorial message
    (PreGameController, Player.addStartGameMessage).
  - **After the first landing:** once the new land is named, the first
    landing is shown, then a tutorial message on building a colony
    (the key, the menu item and the menu).
  - **Meeting natives:** the first-contact dialog adds a paragraph for
    the player's first natives (FirstContactDialog).
  - **Meeting Europeans:** the negotiation at first contact adds a
    paragraph (NegotiationDialog).
- **Engine:** the start message comes with the first turn's start
  (`play(.startTurn)`), once, for a game on its first turn, new or
  loaded.  Answering the new land's name adds the first landing (a
  notice) and the colony message.  The first-contact request has a
  `tutorial` text for the first natives, and the negotiation screen
  one at contact.  The texts are always given; the app decides.
- **App:** a "Tutorial messages" switch on the setup screen, on unless
  turned off.  Tutorial messages are shown in the notice dialog, as
  Java's are in a dialog of their own; the contact paragraphs are added
  to the dialogs.  The colony message names the key B and the Orders
  menu, as on the Mac; on an iPad the button is in the unit panel.
- **Java's first landing panel** has a picture
  (image.flavor.event.firstLanding); here it is a notice, without it.
- **Checked:** PlayTests.firstMoves (the start message once, sailing
  west; the first landing and the colony message after naming the
  land), RequestTests.firstContactTutorial (the paragraph for the
  first natives only), TradePlayTests.firstContact (the paragraph at
  contact).  Five planted bugs, all caught (east and west swapped, the
  start message repeated, the natives' condition reversed, the
  negotiation's context reversed, the wrong menu named).  In the iPad
  simulator: the start message in Japanese on a new game, once.  The
  first landing and the contact paragraphs were not tried in the app.

### Status: translations

- **What Java does:** a language option (automatic, or one of the
  languages there are message files for), read when the client
  starts.  Automatic takes the default locale as it is, so Italian in
  the United States (it_US) finds no file, FreeCol's Italian being
  it_IT.
- **Engine:** `Languages` (FreeColCore) lists the languages as Java's
  getLanguageIdList does (60: English for the base file, none for qqq),
  names each in itself (with Java's own names for arz, hsb, nds, pms and
  be-tarask), and picks the best for the device's languages: the
  language with its region if there is a file for it, else the language
  alone, else any file for the language (it-US gives it_IT, pt gives
  pt_BR, es-MX es_ES).  Chinese goes by script (zh-hant, zh_CN), Serbian
  to sr-ec, Belarusian to be-tarask, Norwegian to nb_NO.  English if
  nothing matches.  `MessageBundle.load` already loaded any language.
- **App:** a Language picker on the setup screen ("Autodetect Language"
  or a language); it applies at once to the setup screen and to games
  started or loaded after.  Games, the setup choices and the app's own
  text all use it.
- **The app's own text:** the words the app writes itself (buttons,
  menus, titles, labels) now come from FreeCol's strings wherever Java
  has the same words: about 220 places, using 137 of its keys: the action names (End Turn,
  Fortify, Build/Join Colony, the moves), the menus, the report names,
  the colony panel's labels, Java's recruit text, the destination
  dialog, the trade route panel, and so on.  `tr(key, english)` gives
  FreeCol's text, or the English if FreeCol has no such key; a key a
  language lacks falls back to the English file, as in Java.
- **Still English:** phrases with no counterpart in FreeCol's strings,
  about 40: "Save these settings…", "Import from Files…", "Play the
  sample game", "Sound…" and "Turn all sound off", "Market", "No
  ships", "Sail to", "At sea", "Work in", "Work on", "Put outside the
  colony", "Board …", "Load onto …", "Add units", "Forces", "No messages
  this turn", "No high scores yet", "Tap where to go", "All that fits",
  the emigrant choice for more than one, "being moved" (VoiceOver) and
  the error messages.  Translating these would need new strings in each
  language.
- **From FreeCol's translations:** some keys are missing in some
  languages (Japanese has no "Build Queue"), so English shows, as in
  Java.  Some Japanese unit names are a plural with one unlabelled
  choice (`{{plural:%number%|ベテラン開拓者}}`), which Java's Messages
  drops, so those units have no name, as in Java.
- **Checked:** `LanguagesTests` (the list, the choice for 20 device
  settings, the names, and loading German and Italian).  In the iPad
  simulator: the setup screen, the game screen and its menu, the
  reports and a colony in German and in Japanese; the picker lists the
  languages in their own scripts.  The Mac app builds.
- **Not done:** right-to-left layout for Arabic, Persian and Hebrew
  (the text is right to left, the layout is not, as in Java); the
  Mac menu bar's own items (Quit, Window) follow the system language.

### Status: speed on large maps (the engine)

- **Measured** with `LargeMapTiming` (run only with `FREECOL_TIMING=1`;
  `FREECOL_MAPSIZE` and `FREECOL_TURNS` set the map and the number of
  turns), a release build on the Mac, a new 200 by 200 game with the
  human player doing nothing, profiled with `sample`.
- **Before:** about 4.3 s to end a turn.  Two things took most of it:
  - **Working out what a player can see** (40%).  Like Java, a player's
    visible tiles are worked out again after each move that changes
    them, and each native move does.  This built a Set of tiles for
    every unit and settlement, hashing tiles by their string ids.  It
    now marks an array by position, as Java's own array does, walking
    each unit's circle of sight without building a list.
  - **Copying sets in Java's order** (20%).  `JavaHashMap` listed its
    keys and values with key paths that Swift resolves at run time on
    every call, and the player's units and a settlement's tiles were
    copied into a new map on every read.  The lists are now built with
    plain loops, and the two copies are kept until the set changes
    (the copy depends only on what is in the set, so it is the same).
- **After:** about 2 s a turn, steady over 60 turns (1.5 to 2.2 s).
  New game: 2.5 s.  The earlier note of 14 s a turn was measured
  another way, in a game further on; it was not repeated.
- **What is left:** spread thin.  Most is the natives' turns: the
  search for targets (which weighs the defender of every settlement it
  passes), defence strength, and each settlement's production.  None of
  it is more than about 15% of a turn.
- **Checked:** the full suite (every game recorded from Java still plays
  the same).
- **Not measured:** an iPad; there is none here.  The map drawing was
  not looked at again.

### Status: sound and music done

- **Files:** iOS can not play Ogg Vorbis, so `swift/scripts/convert-audio.sh`
  decodes the game's 37 sounds and pieces of music with Java's own decoder
  (`tools/dump/OggToWav.java`) and encodes them as AAC in the app's
  `Resources/audio`: 26 MB, against about 92 MB of Ogg.  The 19th-century
  mod's one sound is not converted.
- **Which sound plays when:** the client's sounds are ported from
  InGameController's call sites (`PlayController.sounds`), the server's
  come from its "sound" attribute, in the player's own turn only, and a
  first meeting plays the nation's music.  All reach the app as
  `EngineEvent.sound`.
- **Playing:** `GameAudio` in the app plays one effect and one piece of
  music at a time, each new one stopping the last.  The opening music
  plays at the setup screen, the nation's when a game starts, and then the
  default playlist, shuffled.  The Sound sheet sets the two volumes, each
  down to Off, and has a button to turn all sound off.  It opens from the
  Game menus and from a button on the setup screen, where the music
  begins; at first it opened only during a game.  Music turned off
  pauses, and goes on when turned up.  On the Mac, the audio output went
  idle a few seconds after the sound was turned off.
- **Checked:** `SoundTests` play the actions and check the keys, and that
  each sound in the resources has its file.  These were written by reading
  Java, not against a recording of it.  Planted bugs in sell and unload,
  repeated meetings, the turn check and both illegal-move paths were each
  caught; a first version of the illegal-move test passed with no moves to
  try, and was fixed.  Every converted file opens in AVAudioPlayer on the
  Mac with a length.
- **Not checked:** nobody has listened to it.  In the simulator the app
  starts its audio and the Sound sheet opens, but the volumes' effect and
  the sounds themselves need a person with ears, and playback on a device
  is untried.  The buildingComplete and cashIn sounds, and unloading in a
  colony, are ported but no test plays them.
- **Left out, as Java does by default or by design:** alert sounds
  (`audioAlerts` is off by default, with no option here to turn it on);
  anthems (multiplayer only).  `sound.attack.foot` has no file, so a foot
  attack is silent, as in Java.  Java's refusal to send a ship already on
  the map to the map or a settlement, with its sound, is not ported.
- **For release:** the Ogg files are gone from the iOS repository; see
  "Status: release items".

### The macOS version

A FreeCol app for the Mac, sharing the engine and as many of the screens
as it can with the iOS app.

- **Where it starts from:** FreeColKit already declares macOS 14 and its
  tests run on the Mac, so the engine, server, AI and resources need no
  port.  The work is in the app: its package makes only an iOS
  application, `GameStore.swift` draws the map's images with UIKit, and
  `FreeColApp.swift`, `PlayView.swift` and several sheets use calls that
  only iOS has.
- **Decide first:** a native SwiftUI Mac app or Mac Catalyst.  Try both
  on the current screens before choosing.  Native is expected to suit
  the game better, with menus, windows, the keyboard and the mouse.
  Catalyst is expected to be less work.
- **Build:** a Mac target, which probably means a regular Xcode project,
  since the app package's manifest makes iOS applications.  That project
  would also give the iOS app the iCloud container that step 7 of Phase 5
  left open.
- **Share:** keep the screens in code both apps build, with the
  differences in a small layer (images, sheets and full-screen covers,
  the file pickers, haptics).
- **Make it a Mac app:** a menu bar with the game's commands, Java's
  keyboard shortcuts, right-click in place of long press, hover, a
  resizable window and full screen, and saved games in a normal folder.
- **Check:** the engine is already checked against Java and needs no new
  recordings.  Drive the app on this Mac as the simulator drives the iOS
  app.  A Mac is available, so the speed work can be measured here,
  though that says little about iPads.
- **Release:** signing and notarization for outside the App Store, or the
  Mac App Store; this also depends on the license decision from Phase 0.

### Status: the Mac app runs (Mac Catalyst)

- **Chosen:** Mac Catalyst.  The app package builds for it unchanged
  (`swift/scripts/build-mac.sh`, into `swift/build/mac`), with no Xcode
  project.  A native build of the same screens failed with 68 compile
  errors at about 30 places (UIKit images, the audio session, iOS-only
  modifiers).  Going native later stays possible.
- **Made for the Mac** (`MacCommands.swift`), which an iPad with a
  keyboard or mouse also gets:
  - **New Game:** File > New Game… (Command-N) asks before stopping the
    running game, as Java does, and returns to the setup screen.  The
    Game menu on the top bar offers it too.  It replaces Catalyst's New
    Window, which opened a second window onto the same game.  The app
    package still declares that it supports several windows; nothing in
    the app opens one now.
  - **Menu bar:** Save Game… (Command-S), a Game menu and a Unit menu,
    with Java's keys.  These are W, O, E, T, Space,
    S, F, B, P, R, C, G, Z and D, and the arrows, Home, End, Page Up and
    Page Down for moves.  End Turn is Command-Return, not Java's Return
    alone, which is too easy to press by accident; one probably ended a
    new game's first turn.
  - **Right-click:** opens the tile menu.  Catalyst gives a right click
    to a context menu interaction, not as a touch, so the app catches it
    there and shows its own menu.  The
    `UIApplicationSupportsIndirectInputEvents` key is set.
  - **Window:** at least 900 by 640 points.  Catalyst scales the iPad
    layout to 77%, so on screen that is 693 by 493.
- **New game choices** (`SetupView.swift`, on the iPad too), as Java's
  start game panel and option dialogs offer them:
  - **Choices:** your nation (any of the eight selectable European
    nations) and its national advantage, which follows the nation chosen
    as in Java's PlayersTable.  An Other nations page sets which European
    and native nations play.  The Map Generator Options and Game Options
    pages show the spec's own groups with Java's names.  Each option has
    Java's description as a tooltip, and as an ⓘ button that shows it
    when clicked or tapped, since an iPad has no hover.  They include map
    size, land mass, rivers, mountains, lost city rumours, forests, bonus
    resources, temperature and the game rules.  Each page has a Defaults
    button.  File, text and unit list options are not shown.
  - **Engine:** `NewGameSetup` lists the choices.  `NewGameChoices` makes
    them as Java does after the player logs in: the nation (made
    available, then taken), its type, then the advantage, then the other
    nations' states.
  - **Checked against Java:** MapGenOracle records a fourth new game,
    chosen this way.  It is Portugal with the trade advantage, without
    Spain or the Sioux, with more rumours, more bonuses, more land and no
    fog of war.  The Swift game matches it.  Planted bugs in the
    advantage, the nations' states and the old nation's release each
    failed the test.  Making the nation available before taking it, as
    Java's server requires, changes nothing in the game, so no test
    catches its removal.
  - **Tests:** `NewGameSetupTests` checks that every name and choice is
    worded, not shown as a key.  Two choice lists have no wording in
    Java, which shows their keys; they get their last word here.  It also
    checks a started game for nation, advantage, nations left out and
    options.
  - **Tried in the apps:**
    - **Mac:** Spain and the Sioux turned off, Sweden on, the map wider
      and fog of war off.  The saved game had exactly those.
    - **iPad simulator:** choosing Swedish set the advantage to Building,
      and the game started as Sweden.
  - **Named settings:** the Settings section saves all of these under a
    name and loads them again.  That covers the rules, difficulty,
    nation, advantage, other nations and options; delete with a swipe or
    the context menu.  They are JSON files in the app's Application
    Support folder, where Java's option dialogs save to a file.  Tried in
    the simulator: a save wrote its file.  Loading settings with other
    rules and difficulty brought back Classic, Hard, Sweden with the
    Naval advantage (not Sweden's own Building) and a map 50 wide.
  - **Land mass up to 75%:** the rules' land mass option allowed 15 to
    50%, and now allows up to 75%
    (`data/rules/classic/specification.xml`, which Java reads too).
    - **Why the generators changed:** Java's continent and archipelago
      generators never finished at 75%, and its islands generator not
      even at 50%.  Each keeps placing land masses in open sea and found
      none.  Only the classic generator gave up, lowering its target.
    - **The fix:** `LandMap` gives up on a land mass after 10,000 tries to
      find open sea, and the continent and island loops stop after 100
      land masses in a row fail to place.  Made in both Java's and
      Swift's `LandMap`.
    - **What 75% gives:** how much land fits depends on the map size and
      the distances to the edge.  On the default 40 by 100 map, classic
      gives about 56%, or 80% with the preferred distance to edge at 2.
      Continent gives 65%, archipelago 52% (61% at edge 2), and islands
      40%.
    - **Checked against Java:** MapGenOracle records four more maps, one
      for each generator at 75%, and Swift's match them.  The existing
      maps and new games came out of Java unchanged.  The recorded rule
      sets, and the digests of the 23 bundled maps (which save the
      option), differ only in the option's maximum; the saved games are
      unchanged.  Planted bugs in the two
      limits were caught.  One that stopped the continent loop's count
      resetting after a land mass placed was not, since the 75% continent
      map never needs the reset.  The setup screen's land mass runs from
      15 to 75 (NewGameSetupTests).
    - **Java's own game:** it is built from `src`, as the reference
      script builds it, so it gets the same fix.
  - **Difficulty settings:** a difficulty level's own settings, shown
    for every level and edited for the custom one, as Java's difficulty
    dialog does; see "Status: custom difficulty" below.
- **Crash fixed, colony panel and Europe:** opening either crashed the
  Mac app, for example after founding a colony.  In both full-screen
  covers the store was given to the screen but not to the question
  dialogs attached after it.  An iPad's cover inherits the store from
  the screen behind it, so only the Mac crashed ("No Observable object
  of type GameStore").  The store is now given last, around the dialogs
  too.  The right-click menus, the Sound sheet and the spy sheet are now
  given it explicitly as well.  Found by running the app under lldb.
  Checked on the Mac: the sample game's Build colony opens Fort Nassau's
  panel, and Europe opens.
- **Faster moves:** after every command the engine used to read the
  player's whole copy of the game afresh, written out by the server and
  read back.  That took about 120 ms a move on the default map and
  570 ms on a 200 by 200 one, and the app showed its spinner meanwhile.
  - **Now:** the copy is kept up to date as Java's client keeps its own,
    from what the server sends after the command
    (`FreeColEngine/ClientUpdates.swift`).  It handles updates, partial
    updates, removals, feature changes and stances.  The units in move
    and attack animations are left out, as Java reads them only for the
    animation.  The player itself is read again after each command, as
    some of its fields (tension) change unsent.
  - **Fallback:** anything else (a message not handled, an update from
    another player meanwhile, the end of a turn) reads the copy afresh
    as before.
  - **Result:** moves take 2 to 5 ms on the default map, and about 70 ms
    for the first on a 200 by 200 map.
  - **Fixes found on the way:**
    - A unit read again in place kept a stale experience type, from
      Java's fallback on the previous work type.
    - A copy read afresh lost the placeholder objects made for
      settlements not yet seen, so tiles lost their owning settlement.
      Java's client keeps them; both kinds of read now do.
  - **Checked:** ClientUpdateTests plays two or three turns of seven
    games, every unit making each kind of move it can.  After every
    command, the tiles the player can see and the player itself must
    match a copy read afresh.  Out-of-sight tiles may keep the units
    last seen there, as in Java's client.  Model messages, market data
    sent only on a price change, and a land name not yet answered are
    left out of the comparison, as Java's client has them too.  Planted
    bugs in partial updates, tile updates and the player's re-read were
    caught.  One that left removed objects undisposed was not: the tile
    updates sent with a removal already clear them.
  - **FREECOL_CHECK_UPDATES=1** makes every game check this, printing
    any difference.  Test games made with units on unexplored tiles
    differ until those tiles are explored.
  - **Not timed in the app:** the second copy of the app could not be
    read through Accessibility while the first was open.
  - **Copies without XML text (option B):** the player's copy of the
    game, the updates read into it, and the server's copies of objects
    (`copy`, as for the tiles players last saw) are no longer written as
    XML text and parsed with Foundation's parser.
    - **How:** a recording `FreeColXMLWriter` collects the tags the parser
      would have produced, and `FreeColXMLReader(recorded:)` reads them
      straight back.  The same writers and readers decide what each
      player may see, so the visibility rules are not written twice.
    - **Number parsing:** Java's number parsing has a fast path for plain
      decimals, with the same results.
    - **Result:** the copy takes 60 ms on the default map, down from
      115 ms, and 250 ms on 200 by 200, down from 570 ms.
    - **Checked:** RecordedCopyTests compares the recorded copy with the
      text copy for eight games and every player in them, and they are
      the same.  A planted bug in the recorded attributes was caught.
      Element text is never written by the game, so a bug there could
      not show.
    - **What remains:** building the objects, and the writers' sorting.
    - **Not this:** ending a turn on a 200 by 200 map took 14 s, against
      under 1 s on the default map, almost all of it the computer
      players' turns.  That is now about 2 s: see "Status: speed on
      large maps".
  - **No spinner for a move:** the spinner showed, and the top bar and
    unit panel dimmed, the moment the engine was busy, so even a 5 ms
    move flashed them.  Both now wait until it has been busy for 0.4 s,
    as during the other players' turns; input waits meanwhile without
    showing it.  Checked on the Mac: no spinner during moves.
- **Saved games:** the Mac app is sandboxed, so they are in its container
  (`~/Library/Containers/net.sf.freecol.ios/Data/Documents`).  Import
  and the share button move them in and out.
- **Checked** by driving the app through Accessibility, because this
  session can not capture the screen:
  - **Playing:** the sample game starts and plays.
  - **Keys:** W selects the next unit, and the right arrow moves the
    unit.  Letters typed into a name field stay there and do not trigger
    the shortcuts.
  - **Right-click:** opens the tile menu, but not on top of a sheet.
  - **Saving:** Command-S asks for a name and saves.
  - **Sound sheet:** opens, and the window keeps its minimum size.
- **Found and fixed in the shared screens:**
  - **Prefill:** a naming alert that directly followed another kept the
    last answer, not Java's suggestion.
  - **Crash:** opening a sheet over a notice crashed the app.  Its
    dismissal removed a notice from an empty list.  Now only OK removes
    a notice, and a notice hidden by a sheet shows again after it.
- **Zoom:** a Map menu with Zoom In (+), Zoom Out (-) and Actual Size
  (0), Java's keys, and on-map + and - buttons for a mouse or a finger
  that does not pinch (the iPad too).  They step by Java's quarter,
  from 0.25 to 2, as pinching does.  Checked on the Mac (- to the
  smallest, where Zoom Out is disabled; 0 back) and the iPad simulator
  (+ zooms in).
- **Hover:** resting the pointer on a tile shows what Java's info panel
  says of it (InfoPanel.fillTilePanel): its label, owner, defence bonus,
  movement cost and what it could make, or "Unexplored".  It is checked
  against Java (`TileInfoOracle.java`, `tileinfo.zip`, in TileMenuTests)
  for the tiles round the human player's units in four games.  Two bugs
  planted (the movement cost not divided by three, production in the
  wrong order) are caught.  While choosing where to go, the path follows
  the pointer and one click goes, as Java's updateGoto on the mouse
  moving.  Checked on the Mac through Accessibility.
- **Reports:** a Reports menu with each report on Java's keys (F1 to
  F12, some with Shift).  Checked on the Mac: the keys open the reports
  and switch between them while open.
- **Not done:**
  - **Map controls:** the scroll wheel and two-finger trackpad scrolling
    now pan the map (`ScrollPanReader`, a pan recognizer on the window
    taking scrolling only), on the Mac and on an iPad with a trackpad.
    Built, but not yet tried: the Mac's screen was locked and the
    simulator has no scroll wheel to drive.
  - **Look:** not seen.  Nobody has looked at the Mac window or listened
    to its sound.
  - **Release:** distribution signing and notarization.

### Design: one game seen through the player's eyes (option C)

The player's side of the engine (the port of Java's client) works on a
copy of the game holding what the player may know.  Option C would drop
the copy and have that code read the server's game through a filter.
It comes after option B (above), as the user chose.

- **What the filter must hide** (what Java's writer leaves out for a
  client):
  - **Tiles:** unexplored tiles show nothing; fogged ones show the
    player's last-seen copy, which the server already keeps per player.
    Units on a tile show only while the player sees it, and never inside
    a foreign settlement.
  - **Foreign settlements:** their units, goods, buildings and others'
    contact.  A native settlement shows what the player has learned of
    it.
  - **Other players:** their gold, tax, market, Europe, monarch and
    history; only their tension towards the player.
  - **Foreign units:** cargo, work and some other fields.
- **The hard part:** the client code's own reads, about 140 places in
  6,500 lines, can go through a filter by rote.  But it also calls about
  35 kinds of shared model method that walk the game themselves: move
  type, pathfinding, defenders and combat odds, land claims and prices,
  native settlements' wanted goods and alarm, sailing turns.  On the
  server's objects those would see what the player must not: a defender
  in fog, the braves in a camp.  Each needs a viewing player, in
  FreeColCore, which the server and the AI share and which is checked
  against Java everywhere.
- **Stages, each kept working and committed alone:**
  1. **A player view:** every read the client code makes goes through a
     `PlayerKnowledge` type, still backed by today's copy.  No change in
     behaviour.
  2. **A harness:** the same type backed by the server's game with the
     filter, run beside the copy-backed one in every play test.  It
     records any answer that differs (move types, paths, questions,
     commands sent).
  3. **The shared rules, one group at a time:** move type and the moves
     it allows; pathfinding; combat odds and defenders; settlement
     knowledge (skills, wanted goods, alarm); land claims and prices.
     Each group takes a viewing player, until the harness finds no
     difference.
  4. **Removing the copy,** and ClientUpdates with it, leaving a full
     read only for saving.
- **Cost and gain:** several weeks.  It ends the copy's cost at the end
  of each turn (about 250 ms on a 200 by 200 map after option B) and its
  memory.  Moves already take a few milliseconds.  The risk is drifting
  from Java's client, which the harness and the Java recordings guard
  against.

## Size and order

| Phase              | Java ported                       | Can run in parallel with |
|--------------------|-----------------------------------|--------------------------|
| 0 Comparison tools | –                                 | –                        |
| 1 Model            | ~67k + util/io/option/i18n ~17k   | –                        |
| 2 Data files       | ~7k                               | Phase 1, after step 4    |
| 3 Turn processing  | ~20k                              | UI prototype             |
| 4 AI               | ~25k                              | UI work                  |
| 5 UI               | replaces ~72k                     | Phases 3–4               |
| 6 Polish           | –                                 | –                        |

## Biggest risks

1. **Tiny numeric differences** (rounding, floating point, random
   sequences) breaking the comparison tests. Phase 0's dumps and the exact
   random port keep this under control.
2. **Object lifetime and reference cycles** in the model graph, because
   Swift counts references where Java has a garbage collector. Decide who
   owns what in Phase 1 step 1 and keep to it. (Decided: as in Java, a
   weak registry, strong containment and weak back-references. See 1c.)
3. **Making the UI work well on touch.** This is design work, not
   translation, so prototype it early.
