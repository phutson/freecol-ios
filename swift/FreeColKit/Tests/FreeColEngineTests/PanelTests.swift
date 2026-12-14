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
import Testing

/// Java's tile panel and native settlement panel (TilePanel,
/// IndianSettlementPanel), against `PanelOracle.java` (`panels.zip`):
/// the tiles round the human player's units, and every native
/// settlement as each European player sees it.
@Suite struct PanelTests {
    static let games = ["commands": "freecol-commands-seed1", "natives": "freecol-natives-seed1",
                        "diplomacy": "freecol-diplomacy-seed1", "combat": "freecol-combat-seed1",
                        "aisave-units": "freecol-aisave-units"]

    @Test(arguments: ["commands", "natives", "diplomacy", "combat", "aisave-units"])
    func panelsAsJava(_ name: String) throws {
        try Messages.$scopedBundle.withValue(GameEngineTests.english) {
            let archive = try ZipArchive(contentsOf: PlayerViewTests.oracle.appendingPathComponent("panels.zip"))
            let java = try JSONValue.parse(try #require(try archive.contents(of: name + ".json")))
            let saved = try FreeColSavegameFile(url: PlayerViewTests.oracle.appendingPathComponent(
                "games/\(Self.games[name] ?? name).fsg")).readServerGame()
            let server = try #require(saved.game as? ServerGame)
            let human = try #require(server.livePlayers.first { !$0.isAI })
            var diffs: [String] = []
            func compare(_ key: String, _ ours: [String], _ value: JSONValue) {
                let theirs = (value.arrayValue ?? []).map { $0.stringValue ?? "" }
                if ours != theirs { diffs.append("\(key): ours \(ours), Java's \(theirs)") }
            }

            let view = try PlayerView(of: server, for: human)
            let tiles = (java["tiles"]?.objectValue ?? [:]).sorted { $0.key < $1.key }
            #expect(tiles.count > 20)
            for (key, value) in tiles {
                let xy = key.split(separator: " ").compactMap { Int($0) }
                let tile = try #require(view.tile(MapPosition(x: xy[0], y: xy[1])))
                let panel = try #require(view.tilePanel(tile))
                compare(key, [panel.title] + panel.rows.map { "\($0.label) = \($0.value)" }
                    + panel.production.map { "\($0.goodsTypeId) \($0.text)" }, value)
            }

            let settlements = java["settlements"]?.objectValue ?? [:]
            #expect(!settlements.isEmpty)
            var seen = 0
            for viewer in server.liveEuropeanPlayers where !viewer.isREF {
                let v = try PlayerView(of: server, for: viewer)
                for p in v.game.livePlayers where p.isIndian {
                    for s in p.indianSettlementList where s.tile?.isExplored ?? false {
                        let key = "\(viewer.id ?? "") \(s.id ?? "")"
                        guard let value = settlements[key] else {
                            diffs.append("\(key): not in Java's")
                            continue
                        }
                        seen += 1
                        let panel = try #require(v.settlementPanel(s))
                        compare(key, [panel.title, panel.missionary ?? "-",
                                      panel.skill + " " + (panel.skillUnitTypeId ?? "-"), panel.mostHated]
                            + panel.wanted.map { "\($0.text) | \($0.tip ?? "-") | \($0.goodsTypeId ?? "-")" }, value)
                    }
                }
            }
            #expect(seen == settlements.count)
            #expect(diffs.isEmpty, Comment(rawValue: "\(diffs.count):\n" + diffs.prefix(6).joined(separator: "\n")))
        }
    }
}
