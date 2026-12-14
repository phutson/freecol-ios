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
@testable import FreeColAI
import FreeColCore
import FreeColIO
import FreeColServer
import FreeColTestSupport
import FreeColUtil
import Testing

/// What a European player makes of the items of a diplomatic trade, as
/// its AI values them: colonies, units, goods and inciting, given and
/// received between every pair of Europeans, against Java's
/// TradeItem.evaluateFor (`TradeItemOracle.java`, `tradeitems.zip`).
@Suite struct TradeItemTests {
    static let games = ["commands": "freecol-commands-seed1", "diplomacy": "freecol-diplomacy-seed1",
                        "colonies": "freecol-colonies-seed1", "economy": "freecol-economy-seed1",
                        "combat": "freecol-combat-seed1", "aisave": "freecol-aisave-seed11"]

    static func recorded(_ name: String) throws -> [String] {
        let archive = try ZipArchive(contentsOf: NativeAITests.oracleDirectory.appendingPathComponent("tradeitems.zip"))
        let json = try JSONValue.parse(try #require(try archive.contents(of: name + ".json")))
        return (json.arrayValue ?? []).compactMap(\.stringValue)
    }

    static func byId<T: FreeColGameObject>(_ list: [T]) -> [T] {
        list.sorted { ($0.id ?? "") < ($1.id ?? "") }
    }

    /// The same items as the oracle, in its order, valued by the AI.
    static func values(_ file: String) throws -> [String] {
        let saved = try FreeColSavegameFile(url: NativeAITests.oracleDirectory
            .appendingPathComponent("games/\(file).fsg")).readServerGame()
        let game = try #require(saved.game as? ServerGame)
        let spec = try #require(game.specification)
        let controller = InGameController(game: game, random: JavaRandom(seed: 1))
        let ai = AIMain(game: game, controller: controller)
        let europeans = byId(game.liveEuropeanPlayers.filter { !$0.isREF })
        let all = byId(game.livePlayers)
        var out: [String] = []

        for p in europeans {
            // The human player has no AI; one is made to ask, as Java's
            // evaluateFor is the same code for every player.
            let aip = ai.aiPlayer(p) as? EuropeanAIPlayer ?? EuropeanAIPlayer(ai, p, 0)
            func add(_ what: String, _ item: TradeItem) {
                out.append("\(p.id ?? "") \(what) \(aip.evaluate(item))")
            }
            func someUnits(_ q: Player) -> [FreeColCore.Unit] { Array(byId(Array(q.units)).prefix(6)) }
            for q in europeans where q !== p {
                for c in byId(q.colonyList) {
                    add("colonyFrom \(c.id ?? "")", ColonyTradeItem(game: game, source: q, destination: p, colony: c))
                }
                for c in byId(p.colonyList) {
                    add("colonyTo \(c.id ?? "")", ColonyTradeItem(game: game, source: p, destination: q, colony: c))
                }
                for u in someUnits(q) {
                    add("unitFrom \(u.id ?? "")", UnitTradeItem(game: game, source: q, destination: p, unit: u))
                }
                for u in someUnits(p) {
                    add("unitTo \(u.id ?? "")", UnitTradeItem(game: game, source: p, destination: q, unit: u))
                }
                for (from, to) in [(q, p), (p, q)] {
                    for c in byId(from.colonyList) {
                        var n = 0
                        for gt in spec.storableGoodsTypeList {
                            let amount = c.goodsCount(gt)
                            if amount <= 0 { continue }
                            let g = Goods(game: game, location: c, type: gt, amount: min(amount, 100))
                            add((from === q ? "goodsFrom " : "goodsTo ") + "\(c.id ?? "") \(gt.id ?? "")",
                                GoodsTradeItem(game: game, source: from, destination: to, goods: g))
                            n += 1
                            if n >= 3 { break }
                        }
                    }
                }
                for v in all where v !== p && v !== q {
                    add("incite \(q.id ?? "") \(v.id ?? "")",
                        InciteTradeItem(game: game, source: q, destination: p, victim: v))
                }
            }
            for v in all where v !== p {
                aip.nationSummaries[v.id ?? ""] = NationSummary(v, p)
            }
            for q in europeans where q !== p {
                for v in all where v !== p && v !== q {
                    add("inciteKnown \(q.id ?? "") \(v.id ?? "")",
                        InciteTradeItem(game: game, source: q, destination: p, victim: v))
                }
            }
        }
        // A colony offered, then lost to the other side before the
        // answer, as when captured: no longer the giver's to give.
        for p in europeans {
            for q in europeans where q !== p {
                guard let c = byId(p.colonyList).first else { continue }
                let item = ColonyTradeItem(game: game, source: p, destination: q, colony: c)
                c.changeOwner(q)
                for who in [p, q] {
                    let aip = ai.aiPlayer(who) as? EuropeanAIPlayer ?? EuropeanAIPlayer(ai, who, 0)
                    out.append("\(who.id ?? "") colonyLost \(c.id ?? "") \(aip.evaluate(item))")
                }
                c.changeOwner(p)
            }
        }
        return out
    }

    @Test(arguments: ["commands", "diplomacy", "colonies", "economy", "combat", "aisave"])
    func valuesAsJava(_ name: String) throws {
        try Messages.$scopedBundle.withValue(NativeAITests.english) {
            let java = try Self.recorded(name)
            let ours = try Self.values(try #require(Self.games[name]))
            #expect(ours.count == java.count)
            for (o, j) in zip(ours, java) where o != j {
                Issue.record("\(name): \(o), Java: \(j)")
            }
        }
    }
}
