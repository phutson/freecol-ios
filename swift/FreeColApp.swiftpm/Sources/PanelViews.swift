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

import FreeColEngine
import SwiftUI

/// A tile's panel (Java's TilePanel), from the tile menu: where it is,
/// whose, its defence and movement, and what a colonist (and an expert)
/// could make there.
struct TilePanelView: View {
    @Environment(GameStore.self) private var store
    let panel: TilePanel
    let images: MapImageStore

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(panel.rows.enumerated()), id: \.offset) { _, r in
                    LabeledContent(r.label, value: r.value)
                }
                if !panel.production.isEmpty {
                    Section(tr("report.labour.production", "Production")) {
                        ForEach(Array(panel.production.enumerated()), id: \.offset) { _, m in
                            HStack {
                                GoodsIcon(typeId: m.goodsTypeId, images: images, size: 22)
                                Text(m.text).monospacedDigit()
                            }
                        }
                    }
                }
            }
            .navigationTitle(panel.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(tr("ok", "OK")) { store.tilePanel = nil } }
            }
        }
    }
}

/// A native settlement's panel (Java's IndianSettlementPanel): its
/// missionary, the skill taught, the nation most hated, and the goods
/// wanted.
struct SettlementPanelView: View {
    @Environment(GameStore.self) private var store
    let panel: SettlementPanel
    let images: MapImageStore

    var body: some View {
        NavigationStack {
            List {
                if let missionary = panel.missionary { Text(missionary) }
                LabeledContent(panel.skillHeading, value: panel.skill)
                LabeledContent(panel.mostHatedHeading, value: panel.mostHated)
                if let first = panel.wanted.first {
                    Section(panel.highlyWantedHeading) { wanted(first) }
                }
                if panel.wanted.count > 1 {
                    Section(panel.otherWantedHeading) {
                        ForEach(Array(panel.wanted.dropFirst().enumerated()), id: \.offset) { _, w in wanted(w) }
                    }
                }
            }
            .navigationTitle(panel.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(tr("ok", "OK")) { store.settlementPanel = nil } }
            }
        }
    }

    @ViewBuilder private func wanted(_ w: SettlementPanel.Wanted) -> some View {
        HStack {
            if let id = w.goodsTypeId { GoodsIcon(typeId: id, images: images, size: 22) }
            VStack(alignment: .leading) {
                Text(w.text.isEmpty ? tr("unknown", "Unknown") : w.text)
                if let tip = w.tip { Text(tip).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}
