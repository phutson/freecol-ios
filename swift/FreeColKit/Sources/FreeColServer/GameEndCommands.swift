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

// What a player may do once the game is over for it: play on after
// winning, or come back from defeat as the undead.  Ported from
// server/control/InGameController (continuePlaying, enterRevengeMode).

import FreeColCore
import FreeColUtil

extension InGameController {

    /// Play on after winning (continuePlaying): the victory conditions
    /// are turned off, so the game does not end again.  Only in a game
    /// with one human, and only for the winner; otherwise nothing
    /// changes, as Java only logs it.
    ///
    /// - Returns: No changes, as Java's.
    func continuePlaying(_ player: Player) -> ChangeSet? {
        guard singlePlayer, player === game.checkForWinner(), let spec = game.specification else { return nil }
        spec.setBoolean(GameOptions.victoryDefeatRef, false)
        spec.setBoolean(GameOptions.victoryDefeatEuropeans, false)
        spec.setBoolean(GameOptions.victoryDefeatHumans, false)
        return nil
    }

    /// Come back from defeat as the undead (enterRevengeMode): a ship of
    /// the undead with an undead army aboard, off the player's entry
    /// tile, at war with everyone it had met, and the player's turn.
    ///
    /// - Throws: CommandRefused outside a game with one human, or if the
    ///   rules have no undead units.
    func enterRevengeMode(_ player: Player) throws -> ChangeSet {
        if !singlePlayer {
            throw CommandRefused("Can not enter revenge mode, as this is not a single player game.")
        }
        guard let spec = game.specification else { throw CommandRefused("No specification") }
        let undeads = spec.unitTypeList.filter { $0.hasAbility(Ability.undead) }
        var navalUnits: [UnitType] = [], landUnits: [UnitType] = []
        for undead in undeads {
            if undead.hasAbility(Ability.navalUnit) {
                navalUnits.append(undead)
            } else if undead.hasAbility(Ability.multipleAttacks) {
                landUnits.append(undead)
            }
        }
        guard let navalType = RandomUtils.randomMember("Choose undead navy", navalUnits, random),
              !landUnits.isEmpty else {
            throw CommandRefused("Can not enter revenge mode, because we can not find the undead units.")
        }
        guard let start = player.entryTile?.safeTile(player, random) else {
            throw CommandRefused("Can not enter revenge mode, as there is no entry tile.")
        }

        let cs = ChangeSet()
        let theFlyingDutchman = Unit(game: game, location: start, owner: player, type: navalType)
        let landType = RandomUtils.randomMember("Choose undead army", landUnits, random)!
        _ = Unit(game: game, location: theFlyingDutchman, owner: player, type: landType)
        cs.add(.only(player), player.exploreForUnit(theFlyingDutchman))
        player.isDead = false
        player.changePlayerType(.undead)
        _ = player.addAbility(Ability(Ability.undead))
        player.invalidateCanSeeTiles()

        // No one likes the undead.
        for p in game.livePlayers(excluding: player) where player.hasContacted(p) {
            _ = try player.csChangeStance(.war, p, true, cs)
        }

        // Revenge begins.
        game.currentPlayer = player
        cs.add(.all(), message: SetCurrentPlayerMessage(player))

        // Others can tell something has happened to the player, and
        // perhaps see the units.
        cs.add(.all(), player)
        cs.add(.perhaps(), start)
        try sendToOthers(player, cs)
        return cs
    }
}
