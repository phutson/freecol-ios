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

/// A tile's panel (TilePanel), for reading about a tile from its menu.
public struct TilePanel: Sendable, Equatable {
    /// "Plains (12, 34)", with any river or road.
    public let title: String
    /// Region, owner, owning settlement, defence bonus (when not none)
    /// and movement cost, each a label and a value.
    public let rows: [Row]
    /// What a free colonist could make there, and an expert when more,
    /// as Java lays the labels out: each goods' own number, or "n/m"
    /// with the expert's.
    public let production: [Made]

    public struct Row: Sendable, Equatable {
        public let label: String
        public let value: String
    }

    public struct Made: Sendable, Equatable {
        public let goodsTypeId: String
        public let text: String
    }
}

/// A native settlement's panel (IndianSettlementPanel).
public struct SettlementPanel: Sendable, Equatable {
    /// "Tetonwan, Sioux camp (Content)", with "$" if worth scouting.
    public let title: String
    /// The missionary there, if any.
    public let missionary: String?
    public let skillHeading: String
    public let skill: String
    /// The skill's unit type, once visited.
    public let skillUnitTypeId: String?
    public let mostHatedHeading: String
    public let mostHated: String
    public let highlyWantedHeading: String
    public let otherWantedHeading: String
    /// The goods wanted, most first: what it is called (and the last
    /// sale there), with the sale's tip, once visited.
    public let wanted: [Wanted]

    public struct Wanted: Sendable, Equatable {
        public let text: String
        public let tip: String?
        public let goodsTypeId: String?
    }
}

extension PlayerView {

    /// The panel for a tile (TilePanel's constructor).
    func tilePanel(_ tile: Tile) -> TilePanel? {
        guard tile.isExplored, let tileType = tile.type, let spec = game.specification else { return nil }
        let title = Messages.message(StringTemplate.template("tilePanel.label")
            .addStringTemplate("%label%", tile.label).addAmount("%x%", tile.x).addAmount("%y%", tile.y)) ?? ""
        var rows: [TilePanel.Row] = []
        func row(_ key: String, _ value: String?) {
            if let value { rows.append(TilePanel.Row(label: Messages.message(key), value: value)) }
        }
        if let region = tile.region { row("tilePanel.region", Messages.message(region.label)) }
        if let owner = tile.owner { row("tilePanel.owner", Messages.message(owner.nationLabel)) }
        if let s = tile.owningSettlement { row("tilePanel.settlement", Messages.message(locationLabel(s, for: player))) }
        let defence = tile.defenceBonusPercentage
        if defence != 0 { row("tilePanel.defenseBonus", "\(defence)%") }
        row("tilePanel.movementCost", String(tileType.basicMoveCost / 3))

        // Java keeps one label across the goods: a later goods with an
        // expert bonus but none of its own changes the last label shown.
        let colonist = spec.defaultUnitType
        var made: [TilePanel.Made] = []
        var label: Int?
        for output in tileType.availableProductionTypes(unattended: false).flatMap(\.outputs) {
            guard let gt = output.type else { continue }
            var amount = output.amount
            if let tic = tile.tileItemContainer {
                amount = tic.totalBonusPotential(gt, colonist, amount, onlyNatural: true)
            }
            var expertPotential = amount
            if let expert = spec.expertForProducing(gt) {
                expertPotential = Int(expert.apply(Float(amount), turn: game.turn, gt.id))
            }
            if amount > 0 {
                made.append(TilePanel.Made(goodsTypeId: gt.id ?? "", text: String(amount)))
                label = made.count - 1
            }
            if expertPotential > amount {
                if let i = label {
                    made[i] = TilePanel.Made(goodsTypeId: made[i].goodsTypeId, text: "\(amount)/\(expertPotential)")
                } else {
                    made.append(TilePanel.Made(goodsTypeId: gt.id ?? "", text: String(expertPotential)))
                    label = made.count - 1
                }
            }
        }
        return TilePanel(title: title, rows: rows, production: made)
    }

    /// The panel for a native settlement (IndianSettlementPanel's
    /// constructor).
    func settlementPanel(_ s: IndianSettlement) -> SettlementPanel? {
        guard let owner = s.owner else { return nil }
        let contacted = s.hasContacted(player), visited = s.hasVisited(player)
        var title = (Messages.message(locationLabel(s, for: player)) ?? "") + ", "
            + (Messages.message(StringTemplate.template(s.isCapital ? "indianSettlementPanel.indianCapital"
                                                                    : "indianSettlementPanel.indianSettlement")
                .addStringTemplate("%nation%", owner.nationLabel)) ?? "")
        if let tension = s.alarm(player) { title += " (" + Messages.message(tension.nameKey) + ")" }
        if s.worthScouting(player) { title += "$" } // The unscoutedIndianSettlement resource.
        let n = s.wantedGoodsCount
        let wanted = (0..<max(n, 1)).map { i -> SettlementPanel.Wanted in
            guard visited else { return SettlementPanel.Wanted(text: "", tip: nil, goodsTypeId: nil) }
            guard let gt = s.wantedGoods(i) else {
                return SettlementPanel.Wanted(text: Messages.message("model.indianSettlement.wantedGoodsNone"),
                                              tip: nil, goodsTypeId: nil)
            }
            let sale = player.lastSaleString(s, gt)
            return SettlementPanel.Wanted(text: Messages.name(gt) + (sale.map { " " + $0 } ?? ""),
                                          tip: sale == nil ? nil : player.lastSaleTip(s, gt).flatMap { Messages.message($0) },
                                          goodsTypeId: gt.id)
        }
        return SettlementPanel(
            title: title, missionary: s.missionary.flatMap { Messages.message($0.label(.national)) },
            skillHeading: Messages.message("indianSettlementPanel.learnableSkill"),
            skill: Messages.message(s.learnableSkillLabel(visited)) ?? "",
            skillUnitTypeId: visited ? s.learnableSkill?.id : nil,
            mostHatedHeading: Messages.message("indianSettlementPanel.mostHated"),
            mostHated: Messages.message(s.mostHatedLabel(contacted)) ?? "",
            highlyWantedHeading: Messages.message("indianSettlementPanel.highlyWanted"),
            otherWantedHeading: Messages.message("indianSettlementPanel.otherWanted"),
            wanted: wanted)
    }
}
