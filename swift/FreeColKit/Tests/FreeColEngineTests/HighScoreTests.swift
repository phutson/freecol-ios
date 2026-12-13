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


/// High scores against Java's (HighScoreOracle.java): the entry made for
/// each European player of four games, whether the table takes it and
/// the table after; reading Java's file; and the report's rows.
@Suite struct HighScoreTests {

    static func line(_ s: HighScore) -> String {
        "\(s.playerName)|\(s.nationId ?? "null")|\(s.score)|\(s.level.javaName)|\(s.retirementTurn)"
    }

    static func archive() throws -> ZipArchive {
        try ZipArchive(contentsOf: PlayerViewTests.oracle.appendingPathComponent("highscores.zip"))
    }

    struct Missing: Error { let name: String }

    static func file(_ name: String) throws -> Data {
        guard let data = try archive().contents(of: name) else { throw Missing(name: name) }
        return data
    }

    static func array(_ name: String) throws -> [JSONValue] {
        guard let a = try JSONValue.parse(file(name)).arrayValue else { throw Missing(name: name) }
        return a
    }

    @Test func tableAsJava() throws {
        try Messages.$scopedBundle.withValue(GameEngineTests.english) {
            let steps = try Self.array("steps.json")
            #expect(steps.count == 32)
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent("HighScores-\(UUID().uuidString).xml")
            defer { try? FileManager.default.removeItem(at: file) }
            var games: [String: ServerGame] = [:]
            var diffs: [String] = []
            for (i, step) in steps.enumerated() {
                let name = try #require(step["game"]?.stringValue)
                if games[name] == nil {
                    // Java reads each game afresh on each pass.
                    games = [:]
                }
                let game: ServerGame
                if let g = games[name] {
                    game = g
                } else {
                    let saved = try FreeColSavegameFile(url: PlayerViewTests.oracle.appendingPathComponent(
                        "games/" + name)).readServerGame()
                    game = try #require(saved.game as? ServerGame)
                    games = [name: game]
                }
                let player = try #require(game.getFreeColGameObject(step["player"]?.stringValue ?? "",
                                                                    as: Player.self))
                player.score = Int(try #require(step["score"]?.intValue))
                let hs = HighScore(player: player)
                let entry: [String] = [hs.playerName, hs.nationId ?? "null", hs.nationTypeId ?? "null",
                                       hs.gameUUID, String(hs.score), hs.level.javaName, hs.nationName ?? "null",
                                       hs.difficulty ?? "null", String(hs.unitCount), String(hs.colonyCount),
                                       hs.newLandName ?? "null", String(hs.retirementTurn),
                                       String(hs.independenceTurn)]
                let javaEntry = (step["entry"]?.arrayValue ?? []).map { v in
                    v.stringValue ?? v.intValue.map { String($0) } ?? "?"
                }
                if entry != javaEntry { diffs.append("\(i) entry: ours \(entry), Java's \(javaEntry)") }
                let added = HighScore.record(player, in: file)
                if step["added"] != .bool(added) {
                    diffs.append("\(i) added: ours \(added)")
                }
                let table = HighScore.load(file).map(Self.line)
                let javaTable = (step["table"]?.arrayValue ?? []).map { $0.stringValue ?? "" }
                if table != javaTable { diffs.append("\(i) table: ours \(table), Java's \(javaTable)") }
            }
            #expect(diffs.isEmpty, Comment(rawValue: diffs.prefix(4).joined(separator: "\n")))
        }
    }

    /// Where made-up scores go in made-up tables, as Java's
    /// checkHighScore puts them (HighScoreOracle.CHECKS, the same cases):
    /// ties, a full table and the null UUID decide these.
    @Test func placesAsJava() throws {
        let checks: [([Int], [Int])] = [
            ([1, 1000, 2, 900, 3, 800, 4, 700, 5, 600, 6, 500, 7, 400, 8, 300, 9, 200, 10, 100], [11, 100]),
            ([1, 1000, 2, 900, 3, 800, 4, 700, 5, 600, 6, 500, 7, 400, 8, 300, 9, 200, 10, 100], [11, 101]),
            ([1, 1000, 2, 900, 3, 800, 4, 700, 5, 600, 6, 500, 7, 400, 8, 300, 9, 200, 10, 100], [6, 500]),
            ([1, 1000, 2, 900, 3, 800, 4, 700, 5, 600, 6, 500, 7, 400, 8, 300, 9, 200, 10, 100], [6, 501]),
            ([1, 1000, 2, 900, 3, 800, 4, 700, 5, 600, 6, 500, 7, 400, 8, 300, 9, 200, 10, 100], [10, 100]),
            ([1, 1000, 2, 900, 3, 800, 4, 700, 5, 600, 6, 500, 7, 400, 8, 300, 9, 200, 10, 100], [0, 100]),
            ([1, 1000, 2, 900, 3, 800, 4, 700, 5, 600, 6, 500, 7, 400, 8, 300, 9, 200, 10, 100], [0, 5000]),
            ([1, 1000, 2, 900, 3, 800, 4, 700, 5, 600, 6, 500, 7, 400, 8, 300, 9, 200, 10, 100], [11, -5]),
            ([1, 1000, 0, 900, 1, 800, 0, 700], [1, 900]),
            ([1, 1000, 0, 900, 1, 800, 0, 700], [0, 950]),
            ([1, 1000, 0, 900, 1, 800, 0, 700], [1, 800]),
            ([1, 1000, 0, 900, 1, 800, 0, 700], [1, -1]),
            ([1, 300, 2, 200, 3, 100], [4, 0]),
            ([1, 300, 2, 200, 3, 100], [4, 100]),
            ([], [1, 0]),
            ([], [1, -1]),
        ]
        func score(_ game: Int, _ score: Int) throws -> HighScore {
            let uuid = "00000000-0000-0000-0000-" + String(repeating: "0", count: 12 - String(game).count)
                + String(game)
            let xr = try FreeColXMLReader(string: "<highScore gameUUID=\"\(uuid)\" score=\"\(score)\"/>")
            try xr.nextTag()
            return HighScore(reading: xr)
        }
        let java = try Self.array("checks.json").map { Int($0.intValue ?? 99) }
        #expect(java.count == checks.count)
        var ours: [Int] = []
        for (table, candidate) in checks {
            let scores = try stride(from: 0, to: table.count, by: 2).map { try score(table[$0], table[$0 + 1]) }
            ours.append(HighScore.place(try score(candidate[0], candidate[1]), in: scores))
        }
        #expect(ours == java)
    }

    /// Retiring puts the player in the high scores, which the report
    /// then shows; without a file there are none.
    @Test func retire() async throws {
        let engine = try await RequestTests.engine("commands")
        #expect(await engine.retire() == false)
        #expect(await engine.highScores().isEmpty)
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("HighScores-\(UUID().uuidString).xml")
        defer { try? FileManager.default.removeItem(at: file) }
        await engine.setHighScoreFile(file)
        #expect(await engine.retire())
        let rows = await engine.highScores()
        #expect(rows.count == 1)
        #expect(rows.first?.headline.hasPrefix("Governor ") == true)
        #expect(rows.first?.lines.first?.label == "Year:")
    }

    /// Java's file reads as Java's last table, writes back to the same
    /// table, and the report says what Java's panel says of it.
    @Test func fileAndReportAsJava() throws {
        try Messages.$scopedBundle.withValue(GameEngineTests.english) {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hs-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }
            let javaFile = dir.appendingPathComponent("HighScores.xml")
            try Self.file("HighScores.xml").write(to: javaFile)
            let steps = try Self.array("steps.json")
            let scores = HighScore.load(javaFile)
            #expect(scores.map(Self.line) == (steps.last?["table"]?.arrayValue ?? []).map { $0.stringValue ?? "" })
            let ours = dir.appendingPathComponent("Ours.xml")
            #expect(HighScore.save(scores, to: ours))
            #expect(HighScore.load(ours) == scores)

            let panel = try Self.array("panel.json")
            let rows = highScoreRows(scores)
            #expect(rows.count == panel.count)
            for (row, java) in zip(rows, panel) {
                let theirs = (java.arrayValue ?? []).map { $0.stringValue ?? "" }
                #expect([String(row.score), row.headline] + row.lines.map { "\($0.label) \($0.value)" } == theirs)
            }
        }
    }
}
