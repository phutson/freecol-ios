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
import FreeColIO
import FreeColServer
import FreeColTestSupport
import FreeColUtil
import Testing

/// Java's integrity check (Game.checkIntegrity, which its server runs on
/// every game it loads), against `IntegrityOracle.java`
/// (`integrity.zip`): the economy game, and a copy damaged eleven ways
/// (rivers, a road, a land tile to Europe, units, build queues, a trade
/// route).  For each, the result and problems found without fixing,
/// then with fixing, and the fixed game as saved.
@Suite(.serialized)
struct IntegrityTests {

    static let oracleDirectory = JavaOracle.url.deletingLastPathComponent()

    static func recorded() throws -> [JSONValue] {
        let archive = try ZipArchive(contentsOf: oracleDirectory.appendingPathComponent("integrity.zip"))
        let java = try JSONValue.parse(try #require(try archive.contents(of: "integrity.json")))
        return try #require(java["games"]?.arrayValue)
    }

    static func read(_ name: String) throws -> Game {
        try FreeColSavegameFile(url: oracleDirectory.appendingPathComponent("games/" + name)).readServerGame().game
    }

    /// Java's lines, but for those about the destination never read:
    /// Java keeps a placeholder for it, then drops it and clears the
    /// destination; Swift's reference to it is weak, so the placeholder
    /// is gone as soon as it is read, and the destination with it.  The
    /// game is left the same.  Java names the class of an object never
    /// read as its server class.
    static func lines(_ value: JSONValue?) -> [String] {
        (value?.arrayValue ?? []).compactMap(\.stringValue)
            .filter { !$0.hasPrefix("Uninitialized game ids:  colony:99999") && !$0.hasPrefix("Uninitialized destination") }
            .map(normalized)
    }

    static func normalized(_ line: String) -> String {
        line.replacingOccurrences(of: "(Server", with: "(")
    }

    @Test func checksAsJava() throws {
        let games = try Self.recorded()
        #expect(games.count == 2)
        try Messages.$scopedBundle.withValue(ColonyTurnTests.english) {
            for expected in games {
                let name = try #require(expected["name"]?.stringValue)
                let checked = IntegrityLog()
                let check = try Self.read(name).checkIntegrity(false, checked)
                #expect(check.javaName == expected["check"]?.stringValue, "\(name) check")
                #expect(checked.lines.map(Self.normalized) == Self.lines(expected["checkLog"]), "\(name) check log")

                let game = try Self.read(name)
                let fixed = IntegrityLog()
                let fix = game.checkIntegrity(true, fixed)
                #expect(fix.javaName == expected["fix"]?.stringValue, "\(name) fix")
                #expect(fixed.lines.map(Self.normalized) == Self.lines(expected["fixLog"]), "\(name) fix log")
                let diffs = XmlTree.differences(try NewTurnTests.saveTree(game), expected["save"] ?? .null, "save",
                                                limit: 30)
                #expect(diffs.isEmpty, Comment(rawValue: "\(name):\n" + diffs.joined(separator: "\n")))
            }
        }
    }
}
