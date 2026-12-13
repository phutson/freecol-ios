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
import FreeColUtil
import FreeColXML

/// A high score: a player's score when it retired or won, with what it
/// had (common/model/HighScore).  The best ten are kept in a file.
public struct HighScore: Sendable, Equatable {

    /// The titles scores earn, best first.
    public enum ScoreLevel: String, JavaEnum {
        case continent, country, state, city, mountainRange, river, institute, university, street, school
        case birdOfPrey, tree, flower, rodent, foulSmellingPlant, poisonousPlant, slimeMoldBeetle
        case bloodSuckingInsect, infectiousDisease, parasiticWorm

        public var javaName: String {
            switch self {
            case .continent: "CONTINENT"
            case .country: "COUNTRY"
            case .state: "STATE"
            case .city: "CITY"
            case .mountainRange: "MOUNTAIN_RANGE"
            case .river: "RIVER"
            case .institute: "INSTITUTE"
            case .university: "UNIVERSITY"
            case .street: "STREET"
            case .school: "SCHOOL"
            case .birdOfPrey: "BIRD_OF_PREY"
            case .tree: "TREE"
            case .flower: "FLOWER"
            case .rodent: "RODENT"
            case .foulSmellingPlant: "FOUL_SMELLING_PLANT"
            case .poisonousPlant: "POISONOUS_PLANT"
            case .slimeMoldBeetle: "SLIME_MOLD_BEETLE"
            case .bloodSuckingInsect: "BLOOD_SUCKING_INSECT"
            case .infectiousDisease: "INFECTIOUS_DISEASE"
            case .parasiticWorm: "PARASITIC_WORM"
            }
        }

        public var minimumScore: Int {
            switch self {
            case .continent: 40000
            case .country: 35000
            case .state: 30000
            case .city: 25000
            case .mountainRange: 20000
            case .river: 15000
            case .institute: 12000
            case .university: 10000
            case .street: 8000
            case .school: 7000
            case .birdOfPrey: 6000
            case .tree: 5000
            case .flower: 4000
            case .rodent: 3200
            case .foulSmellingPlant: 2400
            case .poisonousPlant: 1600
            case .slimeMoldBeetle: 800
            case .bloodSuckingInsect: 400
            case .infectiousDisease: 200
            case .parasiticWorm: 0
            }
        }
    }

    /// The most kept.
    public static let numberOfHighScores = 10
    static let nullUUID = "00000000-0000-0000-0000-000000000000"

    /// When it was made, in milliseconds since 1970.
    public var date: Int64
    public var retirementTurn: Int
    /// The turn independence was won, or -1.
    public var independenceTurn: Int
    public var playerName: String
    public var nationId: String?
    public var nationTypeId: String?
    /// The game's UUID, lower case, or the null UUID.
    public var gameUUID: String
    public var score: Int
    public var level: ScoreLevel
    public var nationName: String?
    public var newLandName: String?
    public var difficulty: String?
    public var unitCount: Int
    public var colonyCount: Int

    /// The high score of a player now (HighScore(Player)).
    public init(player: Player, date: Date = Date()) {
        let game = player.game
        self.date = Int64((date.timeIntervalSince1970 * 1000).rounded(.down))
        retirementTurn = game?.turn.number ?? 0
        gameUUID = game?.uuid ?? Self.nullUUID
        score = player.score
        let s = score
        level = ScoreLevel.allCases.first { $0.minimumScore <= s } ?? .parasiticWorm
        playerName = player.name ?? ""
        nationId = player.nationId
        nationTypeId = player.nationType?.id
        colonyCount = player.colonyList.count
        unitCount = player.unitCount
        independenceTurn = player.playerType == .independent ? (game?.turn.number ?? 0) : -1
        nationName = Messages.message(player.nationLabel)
        difficulty = game?.specification?.difficultyLevel
        newLandName = player.newLandName
    }

    /// A high score as the file has it (readAttributes).
    public init(reading xr: FreeColXMLReader) {
        let d = xr.attribute("date", default: Int64(-1))
        if d >= 0 {
            date = d
        } else {
            // @compat 0.11.0: a bug wrote the date as a float.
            let f = xr.attribute("date", default: Float(-1))
            date = f >= 0 && f < Float(Int64.max) ? Int64(f) : Int64((Date().timeIntervalSince1970 * 1000).rounded(.down))
        }
        retirementTurn = xr.attribute("retirementTurn", default: 0)
        independenceTurn = xr.attribute("independenceTurn", default: 0)
        playerName = xr.attribute("playerName", default: "anonymous") ?? "anonymous"
        nationId = xr.attribute("nationId", default: nil as String?)
        nationTypeId = xr.attribute("nationTypeId", default: nil as String?)
        let uuid = xr.attribute("gameUUID", default: nil as String?).flatMap { UUID(uuidString: $0) }
        gameUUID = uuid?.uuidString.lowercased() ?? Self.nullUUID
        score = xr.attribute("score", default: 0)
        level = xr.attribute("level", ScoreLevel.self, default: .parasiticWorm) ?? .parasiticWorm
        nationName = xr.attribute("nationName", default: "Freedonia")
        newLandName = xr.attribute("newLandName", default: "New World")
        difficulty = xr.attribute("difficulty", default: "model.difficulty.medium")
        unitCount = xr.attribute("units", default: 0)
        colonyCount = xr.attribute("colonies", default: 0)
    }

    /// Write it as the file has it (writeAttributes).
    public func write(_ xw: FreeColXMLWriter) {
        xw.writeStartElement("highScore")
        xw.writeAttribute("date", date)
        xw.writeAttribute("retirementTurn", retirementTurn)
        xw.writeAttribute("independenceTurn", independenceTurn)
        xw.writeAttribute("playerName", playerName)
        xw.writeAttribute("nationId", id: nationId)
        xw.writeAttribute("nationTypeId", id: nationTypeId)
        xw.writeAttribute("gameUUID", gameUUID)
        xw.writeAttribute("score", score)
        xw.writeAttribute("level", level)
        if let nationName { xw.writeAttribute("nationName", nationName) }
        if let newLandName { xw.writeAttribute("newLandName", newLandName) }
        xw.writeAttribute("difficulty", id: difficulty)
        xw.writeAttribute("units", unitCount)
        xw.writeAttribute("colonies", colonyCount)
        xw.writeEndElement()
    }

    // MARK: The table

    /// Best first (tidyScores).  Java's tidying also means to cut the
    /// table to its size but only cuts a copy; adding never grows it
    /// past the size anyway.
    static func tidy(_ scores: inout [HighScore]) {
        // A stable sort, as Java's List.sort.
        scores = scores.enumerated().sorted {
            $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset
        }.map(\.element)
    }

    /// Where a high score goes in the table, or -1 for nowhere
    /// (checkHighScore): over an earlier score of the same game that it
    /// beats, else at the end, or over the last if the table is full and
    /// it beats it.
    public static func place(_ highScore: HighScore, in scores: [HighScore]) -> Int {
        let n = scores.count
        if highScore.gameUUID != nullUUID {
            for i in stride(from: n - 1, through: 0, by: -1)
            where scores[i].gameUUID == highScore.gameUUID && highScore.score > scores[i].score {
                return i
            }
        }
        if highScore.score < 0 { return -1 }
        if n == 0 { return 0 }
        if n >= numberOfHighScores { return highScore.score > scores[n - 1].score ? n - 1 : -1 }
        return n
    }

    /// The table in a file, best first; empty if there is none, and
    /// what could be read if it is bad (loadHighScores).
    public static func load(_ url: URL) -> [HighScore] {
        guard let data = try? Data(contentsOf: url), let xr = try? FreeColXMLReader(data: data) else { return [] }
        var scores: [HighScore] = []
        do {
            try xr.nextTag()
            while try xr.moreTags() {
                if xr.localName == "highScore" { scores.append(HighScore(reading: xr)) }
                try xr.swallowTag(xr.localName)
            }
        } catch {}
        tidy(&scores)
        return scores
    }

    /// Write the table to a file (saveHighScores).
    @discardableResult
    public static func save(_ scores: [HighScore], to url: URL) -> Bool {
        var scores = scores
        tidy(&scores)
        let xw = FreeColXMLWriter()
        xw.writeStartElement("highScores")
        for s in scores { s.write(xw) }
        xw.writeEndElement()
        return (try? Data(xw.xml.utf8).write(to: url, options: .atomic)) != nil
    }

    /// Put a player's score in the table in a file, if it earns a place
    /// (newHighScore).
    ///
    /// - Returns: Whether it did.
    @discardableResult
    public static func record(_ player: Player, in url: URL, date: Date = Date()) -> Bool {
        var scores = load(url)
        let hs = HighScore(player: player, date: date)
        let i = place(hs, in: scores)
        if i < 0 { return false }
        if i < scores.count { scores[i] = hs } else { scores.append(hs) }
        return save(scores, to: url)
    }
}
