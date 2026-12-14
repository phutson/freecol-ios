//
//  Copyright (C) 2002-2022   The FreeCol Team
//
//  This file is part of FreeCol.
//
//  FreeCol is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 2 of the License, or
//  (at your option) any later version.
//
//  FreeCol is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with FreeCol.  If not, see <http://www.gnu.org/licenses/>.
//

import Foundation
import FreeColCore
@testable import FreeColEngine
import FreeColIO
import FreeColServer
import FreeColTestSupport
import FreeColXML
import Testing

/// What a player may choose before a new game, and a game started with
/// the choices.  The game itself is checked against Java in
/// MapGenTests.newGames.
@Suite struct NewGameSetupTests {

    static let data = FreeColDataDirectory(url: ReferenceDumps.repositoryRoot.appendingPathComponent("data"))

    static func options(_ g: NewGameSetup.Group) -> [NewGameSetup.Option] {
        g.options + g.groups.flatMap(options)
    }

    @Test(arguments: ["freecol", "classic"])
    func choices(_ rules: String) throws {
        let setup = try NewGameSetup.load(Self.data, rules: rules, difficulty: "model.difficulty.medium",
                                          messages: GameEngineTests.english)
        // Java's table: every nation but the unknown enemy and the REF;
        // the Europeans the player may take; four of them play.
        let playable = setup.nations.filter(\.isPlayable)
        #expect(playable.count == 8)
        #expect(playable.filter(\.playsByDefault).map(\.id)
                == ["model.nation.dutch", "model.nation.french", "model.nation.english", "model.nation.spanish"])
        #expect(setup.nations.contains { !$0.isEuropean && $0.playsByDefault })
        #expect(!setup.advantages.contains { $0.id == "model.nationType.optionOnly" || $0.id == "model.nationType.ref" })
        #expect(setup.groups.map(\.id) == ["mapGeneratorOptions", "gameOptions"])
        // Everything is named, not shown by its key.
        var unnamed: [String] = []
        for n in setup.nations where n.name.hasPrefix("model.") { unnamed.append(n.id) }
        for a in setup.advantages where a.name.hasPrefix("model.") { unnamed.append(a.id) }
        for o in setup.groups.flatMap(Self.options) {
            if o.name.hasSuffix(".name") || o.name.hasPrefix("model.") { unnamed.append(o.id) }
            if case .select(let items) = o.kind, items.contains(where: { $0.label.hasPrefix("model.") }) {
                unnamed.append(o.id + " choices")
            }
        }
        #expect(unnamed.isEmpty, Comment(rawValue: unnamed.joined(separator: ", ")))
        let rumours = try #require(setup.groups.flatMap(Self.options).first { $0.id == "model.option.rumourNumber" })
        #expect(rumours.name == "Number of lost city rumors")
        let landMass = try #require(setup.groups.flatMap(Self.options).first { $0.id == "model.option.landMass" })
        #expect(landMass.kind == .integer(minimum: 15, maximum: 75))
        if case .select(let items) = rumours.kind { #expect(items.count == 5) } else { Issue.record("not a choice") }
    }

    /// A game started with the player's choices: its nation, advantage,
    /// the nations left out, and the options.
    @Test func startWithChoices() async throws {
        let setup = try NewGameSetup.load(Self.data, rules: "freecol", difficulty: "model.difficulty.medium",
                                          messages: GameEngineTests.english)
        let rumours = try #require(setup.groups.flatMap(Self.options).first { $0.id == "model.option.rumourNumber" })
        guard case .select(let items) = rumours.kind, let fewest = items.last?.value else {
            Issue.record("rumours are not a choice")
            return
        }
        let choices = NewGameChoices(nationId: "model.nation.swedish", nationTypeId: "model.nationType.naval",
                                     nationStates: ["model.nation.english": .notAvailable,
                                                    "model.nation.apache": .notAvailable])
        let engine = try GameEngine(newGame: Self.data, options: ["model.option.fogOfWar": .boolean(false),
                                                                  "model.option.rumourNumber": .integer(fewest)],
                                    choices: choices, seed: 7, playerName: "Tester",
                                    messages: GameEngineTests.english)
        var checked = false
        _ = try await engine.serverActs { game, _, human, _ in
            #expect(human.nationId == "model.nation.swedish")
            #expect(human.nationType?.id == "model.nationType.naval")
            #expect(human.name == "Tester")
            let ids = Set(game.livePlayers.compactMap(\.nationId))
            #expect(!ids.contains("model.nation.english") && !ids.contains("model.nation.apache"))
            #expect(ids.contains("model.nation.dutch"))
            #expect(game.specification?.getBoolean("model.option.fogOfWar") == false)
            #expect(game.specification?.getInteger("model.option.rumourNumber") == fewest)
            checked = true
            return ChangeSet()
        }
        #expect(checked)
    }

    /// The difficulty levels, and the chosen one's settings: editable
    /// only for the custom level, with every kind of setting named.
    @Test func difficultyLevels() throws {
        let medium = try NewGameSetup.load(Self.data, rules: "freecol", difficulty: "model.difficulty.medium",
                                           messages: GameEngineTests.english)
        #expect(medium.levels.map(\.id) == ["model.difficulty.veryEasy", "model.difficulty.easy",
                                             "model.difficulty.medium", "model.difficulty.hard",
                                             "model.difficulty.veryHard", "model.difficulty.custom"])
        #expect(medium.levels.map(\.isEditable) == [false, false, false, false, false, true])
        #expect(medium.levels.last?.name == "Custom")
        let shown = try #require(medium.difficulty)
        #expect(Self.options(shown).allSatisfy { !$0.isEditable })
        let custom = try NewGameSetup.load(Self.data, rules: "freecol", difficulty: "model.difficulty.custom",
                                           messages: GameEngineTests.english)
        let group = try #require(custom.difficulty)
        #expect(group.groups.map(\.id) == ["model.difficulty.immigration", "model.difficulty.natives",
                                            "model.difficulty.monarch", "model.difficulty.government",
                                            "model.difficulty.other", "model.difficulty.cheat"])
        let options = Self.options(group)
        let uneditable = options.filter { !$0.isEditable }.map(\.id)
        #expect(uneditable.isEmpty)
        var unnamed: [String] = []
        for o in options {
            if o.name.hasSuffix(".name") || o.name.hasPrefix("model.") { unnamed.append(o.id) }
            if case .choice(let items) = o.kind, items.contains(where: { $0.name.hasPrefix("model.") }) {
                unnamed.append(o.id + " choices")
            }
            if case .units(let list) = o.kind {
                if list.names.values.contains(where: { $0.hasPrefix("model.") }) { unnamed.append(o.id + " names") }
                for c in [list.template].compactMap({ $0 }) + Array(list.members.values) {
                    if c.unitTypes.contains(where: { $0.name.hasPrefix("model.") })
                        || c.roles.values.joined().contains(where: { $0.name.hasPrefix("model.") }) {
                        unnamed.append(o.id + " units")
                    }
                }
            }
        }
        #expect(unnamed.isEmpty, Comment(rawValue: unnamed.joined(separator: ", ")))
        // The REF: four members, each of a fixed type and role, and a
        // template for more, of three types.
        let ref = try #require(options.first { $0.id == "model.option.refSize" })
        guard case .units(let list) = ref.kind, case .units(let members) = ref.value else {
            Issue.record("the REF is not a unit list")
            return
        }
        #expect(members.map(\.optionId) == ["model.option.refSize.soldiers", "model.option.refSize.dragoons",
                                             "model.option.refSize.artillery", "model.option.refSize.menOfWar"])
        #expect(members.map(\.number) == [60, 30, 30, 20])
        #expect(list.members["model.option.refSize.soldiers"]?.unitTypes.count == 1)
        #expect(list.template?.unitTypes.map(\.id) == ["model.unit.kingsRegular", "model.unit.artillery",
                                                        "model.unit.manOWar"])
        #expect(list.template?.roles["model.unit.artillery"]?.map(\.id) == ["model.role.default"])
        #expect(list.template.map { $0.minimum...$0.maximum } == 1...999)
        // The roles each type may take: a veteran any of the
        // mercenaries' roles, artillery and ships none but the default;
        // a colonist neither of the REF's own.
        let mercenaries = try #require(options.first { $0.id == "model.option.mercenaryForce" })
        guard case .units(let hired) = mercenaries.kind, let template = hired.template else {
            Issue.record("the mercenaries are not a unit list")
            return
        }
        #expect(template.roles.mapValues { $0.map(\.id) } == [
            "model.unit.veteranSoldier": ["model.role.default", "model.role.soldier", "model.role.dragoon"],
            "model.unit.artillery": ["model.role.default"], "model.unit.manOWar": ["model.role.default"]])
        let immigrants = try #require(options.first { $0.id == "model.option.immigrants" })
        if case .units(let list) = immigrants.kind, let template = list.template {
            #expect(template.unitTypes.count > 10)
            let roles = try #require(template.roles["model.unit.freeColonist"]).map(\.id)
            #expect(roles.contains("model.role.pioneer") && !roles.contains("model.role.infantry"))
        } else {
            Issue.record("the immigrants are not a unit list")
        }
        let land = try #require(options.first { $0.id == "model.option.buildOnNativeLand" })
        if case .choice(let items) = land.kind { #expect(items.count == 4) } else { Issue.record("not a choice") }
    }

    /// A game started on the custom difficulty level, changed as Java's
    /// difficulty dialog allows (numbers, a check, choices and unit
    /// lists), as Java's MapGenOracle starts it: the game, the
    /// generator's state after it, and the level's settings written.
    @Test func customDifficultyAsJava() async throws {
        let java: JSONValue
        if let dir = ProcessInfo.processInfo.environment["FREECOL_MAPGEN"] {
            java = try JSONValue.parse(try Data(contentsOf: URL(fileURLWithPath: dir)
                .appendingPathComponent("newgames.json")))
        } else {
            let archive = try ZipArchive(contentsOf: PlayerViewTests.oracle.appendingPathComponent("mapgen.zip"))
            java = try JSONValue.parse(try #require(try archive.contents(of: "newgames.json")))
        }
        let expected = try #require(java["games"]?.arrayValue?.first { $0["name"]?.stringValue == "custom" })
        let difficulty = try #require(expected["difficulty"]?.stringValue)
        var values: [String: GameEngine.OptionValue] = [:]
        for (id, v) in expected["difficultyOptions"]?.objectValue ?? [:] {
            switch v {
            case .bool(let b): values[id] = .boolean(b)
            case .string(let s): values[id] = .string(s)
            case .array(let members):
                values[id] = .units(try members.map { m in
                    GameEngine.UnitEntry(optionId: try #require(m["optionId"]?.stringValue),
                                         unitTypeId: try #require(m["unitType"]?.stringValue),
                                         roleId: try #require(m["role"]?.stringValue),
                                         number: Int(try #require(m["number"]?.intValue)))
                })
            default: values[id] = .integer(Int(try #require(v.intValue)))
            }
        }
        #expect(values.count == 7)
        let engine = try GameEngine(newGame: Self.data, difficulty: difficulty, difficultyOptions: values,
                                    seed: try #require(expected["seed"]?.intValue), playerName: "Player",
                                    messages: GameEngineTests.english)
        var diffs: [String] = []
        _ = try await engine.serverActs { game, _, _, random in
            var tree = try XmlTree.parse(game.serialize(.toSave()))
            XmlTree.removeChild(&tree, Specification.tag)
            XmlTree.maskAttribute(&tree, "UUID", "MASKED")
            diffs += XmlTree.differences(tree, expected["save"] ?? .null, "save", limit: 30)
            if random.serializedState != expected["random"]?.stringValue { diffs.append("random differs") }
            let level = try #require(game.specification?.difficultyOptionGroup(difficulty))
            let xw = FreeColXMLWriter(scope: .toSave())
            level.toXML(xw)
            diffs += XmlTree.differences(try XmlTree.parse(xw.xml), expected["level"] ?? .null, "level", limit: 30)
            return ChangeSet()
        }
        #expect(diffs.isEmpty, Comment(rawValue: diffs.prefix(30).joined(separator: "\n")))
    }
}
