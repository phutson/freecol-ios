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

import FreeColCore

/// What the info panel says of a tile (InfoPanel.fillTilePanel), shown
/// on the Mac when the pointer rests on it.
public struct TileInfo: Sendable, Equatable {
    /// The tile's label, or "Unexplored".
    public let label: String
    public let explored: Bool
    /// The owner's nation, if any.
    public let owner: String?
    /// "Defence bonus: …" and "Movement cost: …".
    public let defence: String
    public let movement: String
    /// What the tile could make, most first.
    public let production: [Made]

    public struct Made: Sendable, Equatable {
        public let typeId: String
        public let name: String
        public let amount: Int
    }
}

extension PlayerView {

    func tileInfo(_ tile: Tile) -> TileInfo {
        guard tile.isExplored, let type = tile.type else {
            return TileInfo(label: Messages.message("unexplored"), explored: false, owner: nil,
                            defence: "", movement: "", production: [])
        }
        let produce = type.possibleProduction(unattended: true)
            .sorted { AbstractGoods.compareDescendingAmount($0, $1) < 0 }
        return TileInfo(
            label: Messages.message(tile.label) ?? "", explored: true,
            owner: tile.owner.flatMap { Messages.message($0.nationLabel) },
            defence: Messages.message(StringTemplate.template("infoPanel.defenseBonus")
                .addAmount("%bonus%", tile.defenceBonusPercentage)) ?? "",
            movement: Messages.message(StringTemplate.template("infoPanel.movementCost")
                .addAmount("%cost%", type.basicMoveCost / 3)) ?? "",
            production: produce.compactMap { ag in
                guard let g = ag.type else { return nil }
                return TileInfo.Made(typeId: g.id ?? "", name: Messages.name(g),
                                     amount: tile.potentialProduction(g, nil))
            })
    }
}
