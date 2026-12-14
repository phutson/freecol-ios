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
@testable import FreeColServer
import FreeColTestSupport
import FreeColUtil
import Testing

/// The end of a game for the human player, as Java's client and server
/// play it: the victory dialog and playing on (gameEndedHandler,
/// continuePlaying), and defeat and revenge mode (setDead,
/// enterRevengeMode).  These follow Java's code, not a recording.
@Suite struct GameEndTests {
    static func victory(_ events: [EngineEvent]) -> ServerRequest? {
        RequestTests.requests(events).first { if case .victory = $0 { true } else { false } }
    }

    static func defeat(_ events: [EngineEvent]) -> ServerRequest? {
        RequestTests.requests(events).first { if case .defeated = $0 { true } else { false } }
    }

    /// The player's own snapshot.
    static func me(_ s: GameSnapshot) -> PlayerSnapshot? { s.players.first { $0.id == s.playerId } }

    /// An independent nation wins when the REF is beaten: it is told so
    /// with its high score, and once it plays on, the game does not end
    /// again.
    @Test func victoryAndPlayingOn() async throws {
        let engine = try await RequestTests.engine("commands")
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("HighScores-\(UUID().uuidString).xml")
        defer { try? FileManager.default.removeItem(at: file) }
        await engine.setHighScoreFile(file)
        _ = try await engine.serverActs { game, _, human, _ in
            human.changePlayerType(.independent)
            game.specification?.setBoolean(GameOptions.victoryDefeatRef, true)
            return ChangeSet()
        }

        let won = try await engine.endTurn()
        let request = try #require(Self.victory(won.events))
        guard case let .victory(highScore, highScoreText, text, continuePlaying, quit) = request else { return }
        #expect(highScore)
        #expect(highScoreText == "You achieved a new high score!")
        #expect(text == "You are victorious!")
        #expect(continuePlaying == "Continue Playing")
        #expect(quit == "Quit")
        #expect(await engine.highScores().count == 1)
        #expect(won.snapshot.isPlayersTurn)

        // Quitting is the interface's to do: nothing is sent.
        let quitting = await engine.respond(request, .accept(false))
        #expect(quitting.refusal == nil && quitting.events.isEmpty)

        // Playing on: the next turn brings no victory, nor a second score.
        let onward = await engine.respond(request, .accept(true))
        #expect(onward.refusal == nil)
        let next = try await engine.endTurn()
        #expect(Self.victory(next.events) == nil)
        #expect(next.snapshot.isPlayersTurn)
        #expect(await engine.highScores().count == 1)
    }

    /// A win with no file of high scores, or not earning a place, says so.
    @Test func victoryWithoutAHighScore() async throws {
        let engine = try await RequestTests.engine("commands")
        _ = try await engine.serverActs { game, _, human, _ in
            human.changePlayerType(.independent)
            game.specification?.setBoolean(GameOptions.victoryDefeatRef, true)
            return ChangeSet()
        }
        let request = try #require(Self.victory(try await engine.endTurn().events))
        guard case let .victory(highScore, highScoreText, _, _, _) = request else { return }
        #expect(!highScore)
        #expect(highScoreText == "You did not exceed the current high score.")
        // Not playing on: the game ends again each turn, as in Java.
        #expect(Self.victory(try await engine.endTurn().events) != nil)
    }

    /// Ending the turn as the app does (the play action, asking about
    /// units still waiting) brings what the others' turns sent too.
    @Test func victoryWhenPlayEndsTheTurn() async throws {
        let engine = try await RequestTests.engine("commands")
        _ = try await engine.serverActs { game, _, human, _ in
            human.changePlayerType(.independent)
            game.specification?.setBoolean(GameOptions.victoryDefeatRef, true)
            return ChangeSet()
        }
        let r = try await engine.play(.endTurn, answers: ["endTurn": "yes"])
        #expect(Self.victory(r.events) != nil)
        #expect(r.snapshot.isPlayersTurn)
    }

    /// Playing on is refused, silently as in Java, to a player that has
    /// not won.
    @Test func noPlayingOnWithoutWinning() async throws {
        let engine = try await RequestTests.engine("commands")
        let request = ServerRequest.victory(highScore: false, highScoreText: "", text: "", continuePlaying: "", quit: "")
        _ = await engine.respond(request, .accept(true))
        var options: [Bool?] = []
        _ = try await engine.serverActs { game, _, _, _ in
            options = [GameOptions.victoryDefeatRef, GameOptions.victoryDefeatEuropeans,
                       GameOptions.victoryDefeatHumans].map { game.specification?.getBoolean($0) }
            return ChangeSet()
        }
        #expect(options.contains(true))
    }

    /// A player with nothing left is defeated, and may come back as the
    /// undead: a ship of the undead with an army aboard, at war with all
    /// it has met, and its turn.  Beaten again, it is not offered revenge.
    @Test func defeatAndRevenge() async throws {
        let engine = try await RequestTests.engine("commands")
        let met = try await engine.serverActs { game, _, human, _ in
            // One met, at peace, so revenge has someone to fight.
            if let other = game.livePlayers(excluding: human).first(where: { $0.isIndian }) {
                human.setStance(other, .peace)
                other.setStance(human, .peace)
            }
            for unit in human.units { unit.dispose() }
            human.gold = 0
            return ChangeSet()
        }
        #expect(met.isEmpty)

        let lost = try await engine.endTurn()
        let request = try #require(Self.defeat(lost.events))
        guard case let .defeated(text, revenge, quit) = request else { return }
        #expect(text.hasPrefix("You have been defeated!\n\n"))
        #expect(revenge == "Enter Revenge Mode")
        #expect(quit == "Quit")
        #expect(Self.me(lost.snapshot)?.isDead == true)
        #expect(!lost.snapshot.isPlayersTurn)

        let back = await engine.respond(request, .accept(true))
        #expect(back.refusal == nil)
        #expect(Self.me(back.snapshot)?.isDead == false)
        #expect(Self.me(back.snapshot)?.playerType == "UNDEAD")
        #expect(back.snapshot.isPlayersTurn)
        let own = back.snapshot.ownUnits
        #expect(own.count == 2)
        var stances: [(contacted: Bool, war: Bool)] = []
        _ = try await engine.serverActs { game, _, human, _ in
            #expect(human.hasAbility(Ability.undead))
            for unit in human.units {
                #expect(unit.type?.hasAbility(Ability.undead) == true)
            }
            let ship = human.units.first { $0.isNaval }
            #expect(ship?.unitList.count == 1)
            #expect(ship?.unitList.first?.type?.hasAbility(Ability.multipleAttacks) == true)
            stances = game.livePlayers(excluding: human).filter { !$0.isUnknownEnemy }
                .map { (human.hasContacted($0), human.stance($0) == .war) }
            return ChangeSet()
        }
        #expect(stances.contains { $0.contacted })
        #expect(stances.allSatisfy { !$0.contacted || $0.war })

        // The undead play their turns.
        _ = try await engine.play(.startTurn)
        let turn = try await engine.endTurn()
        #expect(turn.refusal == nil)
        #expect(turn.snapshot.isPlayersTurn)

        // Beaten again: no second revenge.
        _ = try await engine.serverActs { _, _, human, _ in
            for unit in human.units { unit.dispose() }
            return ChangeSet()
        }
        let again = try #require(Self.defeat(try await engine.endTurn().events))
        guard case let .defeated(text2, revenge2, _) = again else { return }
        #expect(revenge2 == nil)
        #expect(text2 == "You have been defeated!")
    }
}
