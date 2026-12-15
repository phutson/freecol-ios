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
import FreeColMap
import SwiftUI

/// The map with what is needed to play on it: the turn and the end
/// turn button, the unit being moved and what it can do, and the
/// client's and server's questions.
struct PlayView: View {
    @Environment(GameStore.self) private var store
    let snapshot: GameSnapshot
    let images: MapImageStore

    var body: some View {
        ZStack(alignment: .top) {
            MapView(snapshot: snapshot, images: images, activeUnitId: store.activeUnitId, path: store.shownPath,
                    onTap: { p in Task { await store.tap(p) } },
                    onLongPress: { p in Task { await store.openTileMenu(p) } },
                    onGotoDrag: { p in Task { await store.dragGoto(to: p) } },
                    onGotoDrop: { p in Task { await store.dropGoto(at: p) } },
                    onHover: { p in Task { await store.hover(p) } },
                    zoom: Binding(get: { store.mapZoom }, set: { store.mapZoom = $0 }))
                .ignoresSafeArea()
            ZoomButtons()
                .padding()
                .padding(.top, 70)
                .frame(maxWidth: .infinity, alignment: .trailing)
            if let info = store.hoverInfo {
                TileInfoCard(info: info, images: images)
                    .padding()
                    .padding(.top, 70)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .allowsHitTesting(false)
            }
            VStack(spacing: 0) {
                TopBar(snapshot: snapshot)
                Spacer()
                if !store.messages.isEmpty { MessagesView(messages: store.messages) }
                if let unit = store.activeUnit { UnitPanel(unit: unit) }
            }
            .padding()
            if store.showsBusy {
                ProgressView().tint(.white).padding().background(.thinMaterial, in: Circle())
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // While a colony or Europe is shown, its own dialogs ask.
        .modifier(Dialogs(active: store.colony == nil && store.europe == nil && store.reports == nil))
        .sheet(isPresented: Binding(get: { store.reports != nil }, set: { if !$0 { store.closeReports() } })) {
            if let reports = store.reports { ReportsView(reports: reports, snapshot: snapshot).environment(store) }
        }
        .modifier(TradeSheets())
        .sheet(isPresented: Binding(get: { store.tileMenu != nil }, set: { if !$0 { store.closeTileMenu() } })) {
            if let menu = store.tileMenu { TileMenuSheet(menu: menu).environment(store) }
        }
        .sensoryFeedback(.impact, trigger: store.combats)
        .sensoryFeedback(.warning, trigger: store.warnings)
        .sensoryFeedback(.success, trigger: snapshot.turn)
        .sensoryFeedback(.selection, trigger: store.activeUnitId)
        .sheet(isPresented: Binding(get: { store.sendingUnitId != nil }, set: { if !$0 { store.sendingUnitId = nil } })) {
            if let id = store.sendingUnitId { DestinationSheet(unitId: id).environment(store) }
        }
        .sheet(isPresented: Binding(get: { store.routes != nil }, set: { if !$0 { store.closeRoutes() } })) {
            if let routes = store.routes { TradeRoutesView(screen: routes).environment(store) }
        }
        .sheet(isPresented: Binding(get: { store.tilePanel != nil }, set: { if !$0 { store.tilePanel = nil } })) {
            if let panel = store.tilePanel { TilePanelView(panel: panel, images: images).environment(store) }
        }
        .sheet(isPresented: Binding(get: { store.settlementPanel != nil },
                                    set: { if !$0 { store.settlementPanel = nil } })) {
            if let panel = store.settlementPanel {
                SettlementPanelView(panel: panel, images: images).environment(store)
            }
        }
        // The game is won: answered only by its buttons.
        .sheet(isPresented: Binding(get: { store.victory != nil }, set: { _ in })) {
            if let victory = store.victory { VictoryView(request: victory, images: images).environment(store) }
        }
        .fullScreenCover(isPresented: Binding(get: { store.europe != nil }, set: { if !$0 { store.closeEurope() } })) {
            if let europe = store.europe, let snapshot = store.snapshot {
                EuropeView(europe: europe, snapshot: snapshot, images: images)
                    .modifier(Dialogs())
                    // Last, so the dialogs have the store too: on the Mac
                    // a cover does not inherit the presenter's.
                    .environment(store)
            }
        }
        .fullScreenCover(isPresented: Binding(get: { store.colony != nil }, set: { if !$0 { store.closeColony() } })) {
            if let colony = store.colony, let snapshot = store.snapshot {
                ColonyView(colony: colony, snapshot: snapshot, images: images)
                    .modifier(Dialogs())
                    // Last, so the dialogs have the store too: on the Mac
                    // a cover does not inherit the presenter's.
                    .environment(store)
            }
        }
    }
}

/// The nation, the turn and gold, and ending the turn.
struct TopBar: View {
    @Environment(GameStore.self) private var store
    let snapshot: GameSnapshot
    @State private var saveName = ""
    @State private var newName = ""

    var body: some View {
        HStack {
            Text("\(snapshot.player?.nationName ?? "") — \(snapshot.turnName)")
                .font(.headline)
            if let gold = snapshot.player?.gold { Text("\(gold) \(tr("gold", "gold"))").monospacedDigit() }
            Spacer()
            Menu(tr("menuBar.game", "Game")) {
                Button(tr("menuBar.report", "Reports")) { Task { await store.openReports() } }
                Button(tr("tradeRouteAction.name", "Trade routes")) { Task { await store.openRoutes() } }
                Button(tr("newAction.name", "New game") + "…") { store.stopGamePrompt = true }
                Button(tr("saveAction.name", "Save") + "…") { store.savePrompt = true }
                Button("Sound…") { store.soundSettingsShown = true }
                Button(tr("retireAction.name", "Retire") + "…") { store.retirePrompt = true }
            }
            if snapshot.europe != nil {
                Button(tr("europeAction.name", "Europe")) { Task { await store.openEurope() } }
            }
            Button(tr("waitAction.name", "Next unit")) { Task { await store.play(.wait) } }
            Button(tr("endTurnAction.name", "End turn")) { Task { await store.play(.endTurn) } }
                .buttonStyle(.borderedProminent)
                .disabled(!snapshot.isPlayersTurn)
        }
        .padding(10)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
        // Input waits while the engine works; the controls dim only if
        // that takes a while.
        .allowsHitTesting(!store.busy)
        .disabled(store.showsBusy)
        .alert(tr("renameAction.name", "Rename the colony"), isPresented: Binding(get: { store.renamingColonyId != nil },
                                                         set: { if !$0 { store.renamingColonyId = nil } })) {
            TextField(tr("name", "Name"), text: $newName)
                .onAppear { newName = snapshot.colony(store.renamingColonyId ?? "")?.name ?? "" }
            Button(tr("rename", "Rename")) {
                if let id = store.renamingColonyId {
                    Task { await store.play(.renameColony(colonyId: id, name: newName)) }
                }
            }
            Button(tr("cancel", "Cancel"), role: .cancel) {}
        }
        .alert(tr("saveAction.name", "Save the game"), isPresented: Binding(get: { store.savePrompt }, set: { store.savePrompt = $0 })) {
            TextField(tr("name", "Name"), text: $saveName)
                .onAppear { saveName = "\(snapshot.player?.nationName ?? "") \(snapshot.turnName)" }
            Button(tr("save", "Save")) { Task { await store.save(as: saveName) } }
            Button(tr("cancel", "Cancel"), role: .cancel) {}
        }
        .alert(tr("stopCurrentGame.text", "A game is already running."),
               isPresented: Binding(get: { store.stopGamePrompt }, set: { store.stopGamePrompt = $0 })) {
            Button(tr("stopCurrentGame.yes", "Stop Game"), role: .destructive) { store.stopGame() }
            Button(tr("cancel", "Cancel"), role: .cancel) {}
        }
        .alert(tr("retireDialog.areYouSure.text", "Are you sure you want to retire?"),
               isPresented: Binding(get: { store.retirePrompt }, set: { store.retirePrompt = $0 })) {
            Button(tr("retireAction.name", "Retire"), role: .destructive) { Task { await store.retire() } }
            Button(tr("cancel", "Cancel"), role: .cancel) {}
        } message: {
            Text("Your score goes in the high scores if it earns a place, and the game ends.")
        }
    }
}

/// The music and sound effect volumes (the client options).
struct SoundSettings: View {
    @Environment(GameStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(GameAudio.musicVolumeKey) private var music = 100.0
    @AppStorage(GameAudio.effectsVolumeKey) private var effects = 100.0

    var body: some View {
        NavigationStack {
            Form {
                volume(tr("music", "Music"), $music)
                volume(tr("installer.SoundEffects", "Sound effects"), $effects)
                Section {
                    Button("Turn all sound off") {
                        music = 0
                        effects = 0
                    }
                    .disabled(music == 0 && effects == 0)
                }
            }
            .navigationTitle("Sound")
            .toolbar { Button(tr("close", "Done")) { dismiss() } }
            .onChange(of: music) { store.audio?.volumesChanged() }
            .onChange(of: effects) { store.audio?.volumesChanged() }
        }
    }

    private func volume(_ title: String, _ value: Binding<Double>) -> some View {
        LabeledContent(title) {
            HStack {
                Slider(value: value, in: 0...100, step: 5)
                Text(value.wrappedValue == 0 ? tr("clientOptions.gui.moveAnimationSpeed.off", "Off") : "\(Int(value.wrappedValue))%")
                    .monospacedDigit()
                    .frame(width: 44, alignment: .trailing)
            }
        }
    }
}

/// The turn's messages, most recent last.
struct MessagesView: View {
    let messages: [String]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(messages.enumerated()), id: \.offset) { Text($0.element).font(.callout) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 90)
        .padding(10)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
        .padding(.bottom, 8)
    }
}

/// The unit being moved: what it is, its moves, a pad to move it, and
/// the unit actions open to it (the map controls' unit buttons).
struct UnitPanel: View {
    @Environment(GameStore.self) private var store
    let unit: UnitSnapshot

    /// Moves in thirds, as Java shows them ("1 2/3").
    private var moves: String {
        let whole = unit.movesLeft / 3, part = unit.movesLeft % 3
        return part == 0 ? "\(whole)" : whole == 0 ? "\(part)/3" : "\(whole) \(part)/3"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            DirectionPad { d in Task { await store.play(.move(unitId: unit.id, direction: d)) } }
            VStack(alignment: .leading, spacing: 8) {
                Text(unit.label).font(.headline)
                Text("\(trLabel("infoPanel.moves", "Moves")) \(moves)" + Self.stateName(unit.state)).font(.subheadline).foregroundStyle(.secondary)
                actions
                if store.choosingGoto && !store.draggingGoto {
                    // With a pointer, the way follows it and one click goes.
                    Text(store.gotoPath == nil ? "Tap where to go."
                         : store.hoverTile != nil ? "Click to go there." : "Tap again to go there.")
                        .font(.callout)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        // Input waits while the engine works; the controls dim only if
        // that takes a while.
        .allowsHitTesting(!store.busy)
        .disabled(store.showsBusy)
    }

    private var actions: some View {
        let a = store.actions
        let improvements = (a?.improvements ?? [:]).filter(\.value).keys.sorted()
        return FlowLayout {
            button(tr("waitAction.name", "Wait")) { await store.play(.wait) }
            button(tr("skipUnitAction.name", "Done")) { await store.play(.skip(unitId: unit.id)) }
            button(tr("sentryAction.name", "Sentry")) { await store.play(.changeState(unitId: unit.id, state: "SENTRY")) }
            button(tr("fortifyAction.name", "Fortify"), enabled: a?.fortify == true) {
                await store.play(.changeState(unitId: unit.id, state: "FORTIFYING"))
            }
            ForEach(improvements, id: \.self) { suffix in
                button(Self.improvementNames[suffix] ?? suffix) {
                    await store.play(.improve(unitId: unit.id, improvementTypeId: "model.improvement." + suffix))
                }
            }
            button(tr("buildColonyAction.name", "Build colony"), enabled: a?.buildColony == true) { await store.play(.buildColony(unitId: unit.id)) }
            if store.choosingGoto {
                button("Cancel go to") { store.stopGoto() }
            } else {
                button(tr("gotoAction.name", "Go to"), enabled: a?.gotoTile == true) { store.startGoto() }
            }
            if unit.isNaval { button(tr("europeAction.name", "Europe")) { await store.goToEurope() } }
            if unit.destinationId != nil || unit.state != "ACTIVE" {
                button(tr("clearOrdersAction.name", "Clear orders")) { await store.play(.clearOrders(unitId: unit.id)) }
            }
            button(tr("disbandUnitAction.name", "Disband")) { await store.play(.disband(unitId: unit.id)) }
            button(tr("selectDestinationDialog.text", "Send to")) { store.sendingUnitId = unit.id }
            if unit.isCarrier { RouteMenu(unitId: unit.id).buttonStyle(.bordered) }
        }
    }

    static var improvementNames: [String: String] {
        ["plow": tr("plowAction.name", "Plow"), "road": tr("roadAction.name", "Road"),
         "clearForest": tr("clearForestAction.name", "Clear forest")]
    }

    /// A unit's state after its moves, in FreeCol's words where it has
    /// them; nothing for an active unit.
    static func stateName(_ state: String) -> String {
        switch state {
        case "ACTIVE": ""
        case "SENTRY": " · " + tr("sentry", "sentry")
        case "FORTIFIED": " · " + tr("model.modifier.fortified.name", "fortified")
        case "FORTIFYING": " · " + tr("fortifyAction.name", "fortifying")
        default: " · " + state.lowercased()
        }
    }

    private func button(_ title: String, enabled: Bool = true, _ action: @escaping () async -> Void) -> some View {
        Button(title) { Task { await action() } }
            .buttonStyle(.bordered)
            .disabled(!enabled)
    }
}

/// Eight arrows for the directions on the map, as the screen shows them:
/// north up, east right.
struct DirectionPad: View {
    let move: (String) -> Void

    private static let rows = [[("NW", "arrow.up.left"), ("N", "arrow.up"), ("NE", "arrow.up.right")],
                               [("W", "arrow.left"), ("", ""), ("E", "arrow.right")],
                               [("SW", "arrow.down.left"), ("S", "arrow.down"), ("SE", "arrow.down.right")]]

    var body: some View {
        Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            ForEach(0..<3, id: \.self) { r in
                GridRow {
                    ForEach(0..<3, id: \.self) { c in
                        let (d, icon) = Self.rows[r][c]
                        if d.isEmpty {
                            Color.clear.frame(width: 44, height: 44)
                        } else {
                            Button { move(d) } label: { Image(systemName: icon).frame(width: 44, height: 44) }
                                .buttonStyle(.bordered)
                                .accessibilityLabel(tr("moveAction.\(d).name", "Move \(d)"))
                        }
                    }
                }
            }
        }
    }
}

/// Buttons wrapped onto as many rows as they need.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let placed = arrange(bounds.width, subviews)
        for (view, at) in zip(subviews, placed.points) {
            view.place(at: CGPoint(x: bounds.minX + at.x, y: bounds.minY + at.y), proposal: .unspecified)
        }
    }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (size: CGSize, points: [CGPoint]) {
        var points: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += s.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, s.height)
        }
        return (CGSize(width: widest, height: y + rowHeight), points)
    }
}

/// The client's questions, the server's requests, and what the player
/// is told, as alerts.
struct Dialogs: ViewModifier {
    @Environment(GameStore.self) private var store
    /// Whether these dialogs are the ones showing (a full screen cover
    /// shows its own).
    var active = true
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .alert(store.question?.text ?? "", isPresented: binding(active && !sheetShown && store.question != nil) { store.dismissQuestion() },
                   presenting: store.question) { q in
                if q.choices.isEmpty {
                    TextField(q.suggestion.flatMap { Int($0) } != nil ? "Amount" : "Name", text: $name)
                        .onAppear { name = q.suggestion ?? "" }
                    Button(tr("ok", "OK")) { store.answer(name) }
                    Button(tr("cancel", "Cancel"), role: .cancel) { store.dismissQuestion() }
                } else {
                    ForEach(q.choices, id: \.id) { c in
                        Button(c.label) { store.answer(c.id) }
                    }
                }
            }
            // One alert can follow another without the field reappearing:
            // each question's suggestion is set as it comes.
            .onChange(of: store.question) { _, q in
                if let q, q.choices.isEmpty { name = q.suggestion ?? "" }
            }
            .onChange(of: store.requests.first) { _, r in
                switch r {
                case let .newLandName(_, suggestion, _), let .newRegionName(_, _, _, suggestion, _): name = suggestion
                default: break
                }
            }
            .alert(requestTitle, isPresented: binding(active && !sheetShown && store.question == nil && !store.requests.isEmpty
                                                    && store.victory == nil) {},
                   presenting: store.requests.first) { r in
                switch r {
                case let .newLandName(_, suggestion, _), let .newRegionName(_, _, _, suggestion, _):
                    TextField(tr("name", "Name"), text: $name).onAppear { name = suggestion }
                    Button(tr("ok", "OK")) { store.answer(r, .name(name)) }
                case .firstContact:
                    Button(tr("accept", "Accept")) { store.answer(r, .accept(true)) }
                    Button(tr("reject", "Refuse"), role: .cancel) { store.answer(r, .accept(false)) }
                case let .monarch(_, _, _, yes, no):
                    if let yes { Button(yes) { store.answer(r, .accept(true)) } }
                    Button(no, role: .cancel) { store.answer(r, .accept(false)) }
                case let .chooseFather(fathers):
                    ForEach(fathers, id: \.id) { f in
                        Button("\(f.name) (\(f.typeName))") { store.answer(r, .choice(f.id)) }
                    }
                case let .emigrate(_, _, _, choices):
                    ForEach(Array(choices.enumerated()), id: \.offset) { i, c in
                        Button(c) { store.answer(r, .choice(String(i))) }
                    }
                case let .nativeDemand(_, _, _, _, _, _, yes, no):
                    Button(yes) { store.answer(r, .accept(true)) }
                    Button(no, role: .cancel) { store.answer(r, .accept(false)) }
                case let .loot(_, _, goods, space, _):
                    ForEach(Array(goods.enumerated()), id: \.offset) { _, g in
                        Button("\(g.amount) \(g.typeId.split(separator: ".").last ?? "")") {
                            store.answer(r, .goods([g]))
                        }
                    }
                    if goods.count > 1 && space > 1 {
                        Button("All that fits") { store.answer(r, .goods(Array(goods.prefix(space)))) }
                    }
                    Button(tr("none", "None"), role: .cancel) { store.answer(r, .goods([])) }
                case .incite:
                    Button(tr("yes", "Yes")) { store.answer(r, .accept(true)) }
                    Button(tr("no", "No"), role: .cancel) { store.answer(r, .accept(false)) }
                case let .defeated(_, revenge, quit):
                    if let revenge { Button(revenge) { store.answer(r, .accept(true)) } }
                    // Java's confirm dialog's other choice; as the cancel
                    // role, the system adds no Cancel of its own.
                    Button(quit, role: .cancel) { store.answer(r, .accept(false)) }
                case .nativeTrade, .negotiation, .victory:
                    // Shown in their own sheets.
                    EmptyView()
                }
            } message: { r in
                switch r {
                case let .firstContact(_, _, _, _, text, tutorial):
                    Text(tutorial.map { Tutorial.isOn ? text + "\n\n" + $0 : text } ?? text)
                case let .monarch(_, _, text, _, _),
                     let .emigrate(_, _, text, _), let .nativeDemand(_, _, _, _, _, text, _, _),
                     let .incite(_, _, _, _, text):
                    Text(text)
                case let .chooseFather(fathers):
                    Text(fathers.map { "\($0.name): \($0.description)" }.joined(separator: "\n\n"))
                case let .defeated(text, _, _):
                    // The first line is the title.
                    Text(text.components(separatedBy: "\n\n").dropFirst().joined(separator: "\n\n"))
                default:
                    EmptyView()
                }
            }
            .alert(store.notices.first ?? "",
                   isPresented: binding(active && !sheetShown && store.question == nil && store.requests.isEmpty && !store.notices.isEmpty) {}) {
                // Only OK takes a notice away: one hidden by a sheet
                // shows again after it.
                Button(tr("ok", "OK")) { if !store.notices.isEmpty { store.notices.removeFirst() } }
            }
    }

    private var requestTitle: String {
        switch store.requests.first {
        case let .newLandName(_, _, text)?, let .newRegionName(_, _, _, _, text)?: text
        case let .firstContact(_, _, _, title, _, _)?, let .monarch(_, title, _, _, _)?: title
        case .chooseFather?: tr("chooseFoundingFatherDialog.title", "Continental Congress")
        case let .emigrate(count, _, _, _)?: count > 1 ? "Choose \(count) emigrants" : tr("emigrationDialog.chooseImmigrant", "Choose an emigrant")
        case let .nativeDemand(_, _, _, _, title, _, _, _)?, let .loot(_, _, _, _, title)?: title
        case .incite?: tr("missionarySettlement.incite", "Incite")
        case let .defeated(text, _, _)?: text.components(separatedBy: "\n\n").first ?? text
        case .nativeTrade?, .negotiation?, .victory?, nil: ""
        }
    }

    /// Whether a trade, negotiation or spy's sheet is up, which an
    /// alert would dismiss.
    private var sheetShown: Bool {
        store.trade != nil || store.negotiation != nil || store.spiedColony != nil || store.routes != nil
            || store.sendingUnitId != nil || store.tileMenu != nil || store.tilePanel != nil
            || store.settlementPanel != nil
    }

    /// A presentation binding that runs an action when dismissed.
    private func binding(_ shown: Bool, onDismiss: @escaping () -> Void) -> Binding<Bool> {
        Binding(get: { shown }, set: { if !$0 { onDismiss() } })
    }
}

/// Zooming the map in and out, for a mouse or a finger that does not
/// pinch (Java's zoom in and out actions).
/// What the pointer rests on (Java's info panel for a tile): its name,
/// owner, defence, movement and what it could make.
struct TileInfoCard: View {
    let info: TileInfo
    let images: MapImageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(info.label).font(.headline)
            if info.explored {
                if let owner = info.owner { Text(owner).font(.subheadline) }
                Text(info.defence).font(.caption)
                Text(info.movement).font(.caption)
                if !info.production.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(info.production, id: \.typeId) { g in
                            HStack(spacing: 1) {
                                GoodsIcon(typeId: g.typeId, images: images, size: 16)
                                Text("\(g.amount)").font(.caption).monospacedDigit()
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(g.amount) \(g.name)")
                        }
                    }
                }
            }
        }
        .padding(8)
        .frame(maxWidth: 240, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}

struct ZoomButtons: View {
    @Environment(GameStore.self) private var store

    var body: some View {
        VStack(spacing: 0) {
            Button { store.zoomIn() } label: { Image(systemName: "plus").frame(width: 36, height: 36) }
                .disabled(!store.canZoomIn)
                .accessibilityLabel(tr("zoomInAction.name", "Zoom in"))
            Divider().frame(width: 36)
            Button { store.zoomOut() } label: { Image(systemName: "minus").frame(width: 36, height: 36) }
                .disabled(!store.canZoomOut)
                .accessibilityLabel(tr("zoomOutAction.name", "Zoom out"))
        }
        .buttonStyle(.borderless)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
        .help("Zoom the map")
    }
}
