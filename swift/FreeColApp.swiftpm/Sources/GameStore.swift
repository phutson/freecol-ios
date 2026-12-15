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
import FreeColEngine
import FreeColIO
import FreeColMap
import FreeColResources
import FreeColServer
import Foundation
import Observation
import UIKit

/// The game being shown: the engine running it, the human player's
/// latest snapshot, what the client is doing (the unit being moved, a
/// goto being chosen, a question waiting), and the images to draw it
/// with.
@MainActor @Observable
final class GameStore {
    private(set) var snapshot: GameSnapshot?
    private(set) var images: MapImageStore?
    private(set) var failure: String?
    private var engine: GameEngine?

    /// Whether the engine is busy (the others' turns can take a while).
    /// Input waits meanwhile.
    private(set) var busy = false {
        didSet { if busy != oldValue { busyChanged() } }
    }
    /// Whether to show that it is busy: only once it has been for a
    /// while, so that a move, which takes a few milliseconds, does not
    /// flash a spinner or dim the controls.
    private(set) var showsBusy = false
    private var busyShowing: Task<Void, Never>?

    private func busyChanged() {
        busyShowing?.cancel()
        guard busy else {
            showsBusy = false
            return
        }
        busyShowing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self, !Task.isCancelled, self.busy else { return }
            self.showsBusy = true
        }
    }
    /// The unit being moved, what it can do, and its way to its
    /// destination.
    private(set) var activeUnitId: String?
    private(set) var actions: UnitActions?
    private(set) var destinationPath: UnitPath?
    /// What a long press on a tile offers, while it is shown, and where.
    private(set) var tileMenu: TileMenu?
    private(set) var tileMenuAt: MapPosition?
    /// Counted, for the haptics: fights shown, and refusals and warnings.
    private(set) var combats = 0
    private(set) var warnings = 0
    /// The unit being sent somewhere, while its destinations are shown.
    var sendingUnitId: String?
    /// Whether the player is naming a game to save, or setting the
    /// volumes (asked from the top bar or the menu bar).
    var savePrompt = false
    var soundSettingsShown = false
    /// The map's zoom (Java's map scale).
    var mapZoom = MapZoom.initial
    var canZoomIn: Bool { mapZoom < MapZoom.maximum }
    var canZoomOut: Bool { mapZoom > MapZoom.minimum }
    func zoomIn() { mapZoom = MapZoom.zoomedIn(mapZoom) }
    func zoomOut() { mapZoom = MapZoom.zoomedOut(mapZoom) }

    /// Whether the player is asked to stop the game for a new one.
    var stopGamePrompt = false
    /// Whether the player is asked to retire.
    var retirePrompt = false
    /// The high scores after retiring, with whether the score earned a
    /// place, shown once the game has stopped.
    private(set) var retired: (earned: Bool, scores: [HighScoreRow])?

    /// The high scores file (Java's HighScores.xml in its user data).
    static var highScoreFile: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        return support.appendingPathComponent("HighScores.xml")
    }

    /// Retire (Java's RetireAction): the score goes in the high scores if
    /// it earns a place, the game stops, and the high scores are shown.
    func retire() async {
        guard let engine else { return }
        let earned = await engine.retire()
        let scores = await engine.highScores()
        stopGame()
        retired = (earned, scores)
    }

    func closeRetired() {
        retired = nil
    }

    /// The high scores, as the report shows them.
    func highScores() async -> [HighScoreRow] {
        await engine?.highScores() ?? []
    }
    /// Choosing a goto destination: the tile tapped and the path to it.
    private(set) var choosingGoto = false
    private(set) var gotoTarget: MapPosition?
    private(set) var gotoPath: UnitPath?
    /// The tile the pointer rests on, and what the info panel says of it.
    private(set) var hoverTile: MapPosition?
    private(set) var hoverInfo: TileInfo?
    /// The goto is being chosen by dragging from the unit.
    private(set) var draggingGoto = false
    /// A question the client asks before going on.
    private(set) var question: PlayQuestion?
    private var pending: (action: GameEngine.PlayAction, answers: [String: String])?
    /// What the server asks, one at a time, and what the player is
    /// told.
    private(set) var requests: [ServerRequest] = []
    /// The victory, when it is the request to answer: it has its own
    /// screen, not an alert.
    var victory: ServerRequest? {
        if case .victory = requests.first { requests.first } else { nil }
    }
    var notices: [String] = []
    /// A trade with natives under way, at its latest step.
    private(set) var trade: NativeTradeScreen?
    /// A negotiation to show: one the player starts, or a proposal.
    private(set) var negotiation: Negotiation?
    /// What a spy saw of a foreign colony.
    var spiedColony: ColonyScreen?
    /// The messages of this turn, newest last.
    private(set) var messages: [String] = []
    /// The same messages whole, for the turn report.
    private(set) var turnMessages: [MessageSnapshot] = []
    /// The colony being looked at, as its panel shows it.
    private(set) var colony: ColonyScreen?
    /// Europe, when the player is looking at it.
    private(set) var europe: EuropeScreen?
    /// Where ships in Europe could sail for.
    private(set) var destinations: [String: [DestinationChoice]] = [:]
    /// The role changes on offer for the units shown in Europe or a
    /// colony.
    private(set) var roles: [String: [RoleChoice]] = [:]

    /// The game's data, bundled with the app.
    nonisolated static var dataDirectory: URL? {
        Bundle.main.url(forResource: "data", withExtension: nil)
    }

    var hasGame: Bool { engine != nil }

    // MARK: Language

    /// Counts changes of the language of the app's own text; the setup
    /// screen is rebuilt on each.
    private(set) var languageVersion = 0

    /// Load the strings for the app's own text (the global messages,
    /// which tr reads; each game has its own).  Until loaded, the text
    /// is English.
    func loadLanguage() async {
        guard let data = Self.dataDirectory else { return }
        let bundle = await Task.detached(priority: .userInitiated) { try? GameStore.messages(data) }.value
        if let bundle { Messages.bundle = bundle }
        languageVersion += 1
    }

    /// Choose the language (an id, or Languages.automatic).  It applies
    /// at once to the setup screen, and to games started or loaded
    /// after.
    func setLanguage(_ id: String) async {
        AppLanguage.setting = id
        await loadLanguage()
    }

    /// The sounds and music; the opening music plays at the setup screen.
    private(set) var audio: GameAudio?

    func startAudio() {
        guard audio == nil, let data = Self.dataDirectory else { return }
        audio = GameAudio(dataDirectory: data)
        audio?.play("sound.intro.general")
    }

    /// The path to draw: the goto being chosen, or the active unit's.
    var shownPath: UnitPath? { choosingGoto ? gotoPath : destinationPath }

    var activeUnit: UnitSnapshot? { activeUnitId.flatMap { snapshot?.unit($0) } }

    // MARK: Starting

    /// Start a new game, as the setup screen asks.
    func newGame(playerName: String, rules: String, difficulty: String,
                 options: [String: GameEngine.OptionValue] = [:],
                 levelOptions: [String: GameEngine.OptionValue] = [:],
                 choices: NewGameChoices = NewGameChoices()) async {
        await start {
            let data = FreeColDataDirectory(url: $0)
            return try GameEngine(newGame: data, rules: rules, difficulty: difficulty, options: options,
                                  difficultyOptions: levelOptions, choices: choices, playerName: playerName,
                                  messages: $1)
        }
    }

    /// What may be chosen before a new game under these rules, or nil if
    /// the data can not be read.
    nonisolated static func newGameSetup(rules: String, difficulty: String) async -> NewGameSetup? {
        guard let data = dataDirectory else { return nil }
        return await Task.detached(priority: .userInitiated) {
            try? NewGameSetup.load(FreeColDataDirectory(url: data), rules: rules, difficulty: difficulty,
                                   messages: GameStore.messages(data))
        }.value
    }

    /// Load the bundled saved game.
    func loadSample() async {
        guard let save = Bundle.main.url(forResource: "freecol-commands-seed1", withExtension: "fsg",
                                         subdirectory: "games") else {
            failure = "The sample game is missing from the app."
            return
        }
        await start { try GameEngine(loading: save, messages: $1) }
    }

    private func start(_ make: @escaping @Sendable (URL, MessageBundle) throws -> GameEngine) async {
        guard let data = Self.dataDirectory else {
            failure = "The game's data is missing from the app."
            return
        }
        busy = true
        defer { busy = false }
        do {
            let loaded = try await Task.detached(priority: .userInitiated) {
                let messages = try GameStore.messages(data)
                return (try make(data, messages), try MapImageStore(dataDirectory: data))
            }.value
            engine = loaded.0
            images = loaded.1
            await loaded.0.setHighScoreFile(Self.highScoreFile)
            snapshot = await loaded.0.snapshot()
            if let nation = snapshot?.player?.nationId { audio?.play("sound.intro." + nation) }
            await play(.startTurn)
        } catch {
            failure = "Could not start the game: \(error)"
        }
    }

    // MARK: Playing

    /// Do something on the map; a question stops it until answered.
    func play(_ action: GameEngine.PlayAction) async {
        await run(action, answers: [:])
    }

    private func run(_ action: GameEngine.PlayAction, answers: [String: String]) async {
        guard let engine else { return }
        busy = true
        defer { busy = false }
        do {
            let r = try await engine.play(action, answers: answers)
            await apply(r)
            if let q = r.question {
                question = q
                pending = (action, answers)
            }
        } catch {
            notices.append("\(error)")
        }
    }

    /// Answer the question asked, and go on.  The question is taken at
    /// once, before the alert showing it is dismissed.
    func answer(_ choice: String) {
        guard let q = question, let p = pending else { return }
        question = nil
        pending = nil
        var answers = p.answers
        answers[q.id] = choice
        Task { await run(p.action, answers: answers) }
    }

    /// Leave the question unanswered: nothing more is done.
    func dismissQuestion() {
        question = nil
        pending = nil
    }

    /// Answer what the server asked.  The request is taken at once,
    /// before the alert showing it is dismissed; an emigrant chosen of
    /// several owed asks for the next.
    func answer(_ request: ServerRequest, _ answer: RequestAnswer) {
        requests.removeAll { $0 == request }
        Task {
            guard let engine else { return }
            let r = await engine.respond(request, answer)
            await apply(r)
            switch (request, answer) {
            case (.victory, .accept(false)), (.defeated, .accept(false)):
                // Quit, for a new game (Java's victory and setDead).
                stopGame()
                return
            case (.defeated, .accept(true)):
                // Revenge: the undead's turn begins.
                await play(.startTurn)
            default:
                break
            }
            if case let .emigrate(count, fountain, _, _) = request, count > 1 {
                requests.insert(await engine.emigrationRequest(count: count - 1, fountainOfYouth: fountain), at: 0)
            }
        }
    }

    /// The next step of the native trade.
    /// The trade stays shown until the natives answer, then gives way
    /// to the next step, or closes when there is none.
    func tradeStep(_ choice: NativeTradeChoice) {
        guard let screen = trade else { return }
        Task {
            guard let engine else { return }
            let r = await engine.respond(.nativeTrade(screen), .trade(choice))
            trade = nil
            await apply(r)
        }
    }

    /// The negotiation as its dialog shows it, for the items on the
    /// table.
    func negotiationScreen(_ n: Negotiation, _ items: [TradeOffer], changed: Bool) async -> NegotiationScreen? {
        await engine?.negotiationScreen(n, items: items, changed: changed)
    }

    /// Answer the negotiation with what is on the table.
    func answer(_ n: Negotiation, _ answer: NegotiationAnswer, _ items: [TradeOffer]) {
        negotiation = nil
        self.answer(.negotiation(n), .agreement(answer, items))
    }

    private func apply(_ r: CommandResult) async {
        if r.snapshot.turn != snapshot?.turn {
            messages = []
            turnMessages = []
        }
        snapshot = r.snapshot
        notices += r.notices
        if let refusal = r.refusal {
            notices.append(refusal)
            warnings += 1
        }
        if !r.notices.isEmpty { warnings += 1 }
        for text in r.notices { AccessibilityNotification.Announcement(text).post() }
        for e in r.events {
            switch e {
            case .message(let m) where m.messageType == "TUTORIAL":
                // Shown, as Java's client does, in a dialog of its own,
                // with tutorial messages on.
                if Tutorial.isOn {
                    notices.append(m.text)
                    turnMessages.append(m)
                    AccessibilityNotification.Announcement(m.text).post()
                }
            case .message(let m) where m.shownByDefault:
                messages.append(m.text)
                turnMessages.append(m)
                AccessibilityNotification.Announcement(m.text).post()
            case .message:
                // Hidden by Java's client options by default.
                break
            case .attack: combats += 1
            case .request(.nativeTrade(let screen)): trade = screen
            case .request(.negotiation(let n)): negotiation = n
            case .request(let request): requests.append(request)
            case .notice(let text):
                notices.append(text)
                AccessibilityNotification.Announcement(text).post()
            case .spied(let screen): spiedColony = screen
            case .sound(let key): audio?.play(key)
            case .unitMoved: break
            }
        }
        if r.activeUnitId != activeUnitId { stopGoto() }
        activeUnitId = r.activeUnitId
        await refreshActiveUnit()
        // Java opens a colony's panel on arriving at or founding it.
        if let id = r.colonyToShow ?? colony?.id {
            colony = await engine?.colonyScreen(id)
        }
        if europe != nil { await refreshEurope() }
        await refreshRoles()
    }

    /// The role changes for the units on screen.
    private func refreshRoles() async {
        guard let engine else { return }
        var ids: [String] = europe?.docks ?? []
        if let c = colony {
            ids += c.outsideUnitIds + c.buildings.flatMap(\.unitIds) + c.tiles.flatMap(\.unitIds)
        }
        var r: [String: [RoleChoice]] = [:]
        for id in ids { r[id] = await engine.roleChoices(id) }
        roles = r
    }

    // MARK: Reports

    /// The reports, while they are shown.
    private(set) var reports: Reports?

    struct Reports {
        let congress: CongressReport
        let religion: [ReligionReport]
        let military: UnitReport
        let naval: UnitReport
        let cargo: UnitReport
        let colonies: [ColonyReportRow]
        let education: [SchoolRow]
        let exploration: [RegionRow]
        let foreign: [ForeignRow]
        let history: [HistoryRow]
        let labour: [LabourRow]
        let natives: [NativeNationRow]
        let requirements: [RequirementsRow]
        let trade: TradeReport
        let productionGoods: [(id: String, name: String)]
        let highScores: [HighScoreRow]
    }

    /// The report shown, by its place in ReportsView.titles.
    var reportsTab = 0

    /// Open the reports, at one of them.
    func openReports(at tab: Int? = nil) async {
        guard let engine else { return }
        if let tab { reportsTab = tab }
        reports = Reports(congress: await engine.congressReport(), religion: await engine.religionReport(),
                          military: await engine.unitReport(military: true),
                          naval: await engine.unitReport(military: false), cargo: await engine.cargoReport(),
                          colonies: await engine.colonyReport(), education: await engine.educationReport(),
                          exploration: await engine.explorationReport(), foreign: await engine.foreignReport(),
                          history: await engine.historyReport(), labour: await engine.labourReport(),
                          natives: await engine.nativesReport(), requirements: await engine.requirementsReport(),
                          trade: await engine.tradeReport(), productionGoods: await engine.productionGoods(),
                          highScores: await engine.highScores())
    }

    func productionReport(_ goodsTypeIds: [String]) async -> ProductionReport? {
        await engine?.productionReport(goodsTypeIds: goodsTypeIds)
    }

    // MARK: Trade routes

    /// The trade routes, while they are shown.
    private(set) var routes: TradeRoutesScreen?

    func openRoutes() async {
        routes = await engine?.tradeRoutes()
    }

    func destinations(_ unitId: String, order: DestinationOrder) async -> [DestinationChoice] {
        await engine?.destinations(unitId, order: order) ?? []
    }

    func routeList() async -> [TradeRouteInfo] {
        await engine?.tradeRoutes().routes ?? []
    }

    func closeRoutes() {
        routes = nil
    }

    /// Do something to the routes, and show them as they are then.
    func changeRoutes(_ action: GameEngine.PlayAction) async {
        await play(action)
        await openRoutes()
    }

    func closeReports() {
        reports = nil
    }

    /// Go to what a message of the turn report is about: its colony,
    /// Europe, or the colony a unit is in (Java's report links).
    func openMessageSubject(_ m: MessageSnapshot) async {
        guard let snapshot else { return }
        for id in [m.displayId, m.sourceId].compactMap({ $0 }) {
            if snapshot.colony(id) != nil {
                closeReports()
                return await openColony(id)
            }
            if id.hasPrefix("europe") {
                closeReports()
                return await openEurope()
            }
            if let u = snapshot.unit(id) {
                switch u.place {
                case .building(let c, _), .colonyTile(let c, _):
                    closeReports()
                    return await openColony(c)
                case .europe:
                    closeReports()
                    return await openEurope()
                case .tile(let p) where snapshot.colonies.contains(where: { $0.position == p }):
                    if let c = snapshot.colonies.first(where: { $0.position == p }) {
                        closeReports()
                        return await openColony(c.id)
                    }
                default: break
                }
            }
        }
    }

    // MARK: Saving and loading

    /// Where saved games are kept: the app's documents, so the Files app
    /// shows them.  On the Mac the app is sandboxed, and they are in its
    /// container (Library/Containers/net.sf.freecol.ios/Data/Documents).
    nonisolated static var savesDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// The saved games, newest first.
    nonisolated static var savedGames: [URL] {
        let fm = FileManager.default
        let urls = (try? fm.contentsOfDirectory(at: savesDirectory, includingPropertiesForKeys: [.contentModificationDateKey]))
            ?? []
        return urls.filter { $0.pathExtension == "fsg" }.sorted { a, b in
            let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return da > db
        }
    }

    /// Save the game under a name.
    func save(as name: String) async {
        guard let engine, !name.isEmpty else { return }
        let url = Self.savesDirectory.appendingPathComponent(name).appendingPathExtension("fsg")
        do {
            try await engine.save(to: url)
            notices.append("Saved \(name).")
        } catch {
            notices.append("Could not save: \(error)")
        }
    }

    /// Save the game, kept under one name, as the app goes into the
    /// background, where the system may end it unseen.
    func autosave() async {
        guard let engine else { return }
        try? await engine.save(to: Self.savesDirectory.appendingPathComponent("Autosave").appendingPathExtension("fsg"))
    }

    /// Copy in a saved game from elsewhere (Files, iCloud Drive).
    nonisolated static func importGame(_ url: URL) throws {
        guard url.pathExtension == "fsg" else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: "Not a FreeCol saved game."])
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let to = savesDirectory.appendingPathComponent(url.lastPathComponent)
        if url.standardizedFileURL == to.standardizedFileURL { return }
        try? FileManager.default.removeItem(at: to)
        try FileManager.default.copyItem(at: url, to: to)
    }

    // MARK: The tile menu

    func openTileMenu(_ p: MapPosition) async {
        tileMenuAt = p
        tileMenu = await engine?.tileMenu(p)
    }

    func closeTileMenu() {
        tileMenu = nil
    }

    /// Do what a tile menu's item says.
    func choose(_ item: TileMenuItem) async {
        tileMenu = nil
        guard let at = tileMenuAt else { return }
        let active = activeUnitId
        switch item.kind {
        case .attack:
            if let a = activeUnit?.position,
               let d = Direction.allDirections.first(where: { let s = $0.step(a.x, a.y); return s.x == at.x && s.y == at.y }),
               let active {
                await play(.move(unitId: active, direction: d.javaName))
            }
        case .goTo:
            if let active { await play(.goTo(unitId: active, destination: .tile(at))) }
        case .goToEurope: await goToEurope()
        case .activate:
            if let active { await play(.changeState(unitId: active, state: "ACTIVE")) }
        case .fortify:
            if let active { await play(.changeState(unitId: active, state: "FORTIFYING")) }
        case .skip:
            if let active { await play(.skip(unitId: active)) }
        case .cashIn:
            if let active { await play(.cashIn(unitId: active)) }
        case .clearOrders:
            if let active { await play(.clearOrders(unitId: active)) }
        case .colony(let id): await openColony(id)
        case .rename(let id):
            renamingColonyId = id
        case .settlement(let id):
            settlementPanel = await engine?.settlementPanel(id)
        case .tile:
            tilePanel = await engine?.tilePanel(at)
        case .unit(let id): await play(.select(unitId: id))
        case .dumpCargo(let id): await play(.dumpCargo(carrierId: id))
        case .activateAll: await play(.activateAll(at))
        case .goods: break
        }
    }

    /// The colony being renamed, while its name is asked for.
    var renamingColonyId: String?
    /// A tile's or a native settlement's panel, read from the tile menu.
    var tilePanel: TilePanel?
    var settlementPanel: SettlementPanel?

    /// Load a saved game.
    func load(_ url: URL) async {
        await start { try GameEngine(loading: url, messages: $1) }
    }

    // MARK: Europe

    func openEurope() async {
        await refreshEurope()
        await refreshRoles()
    }

    private func refreshEurope() async {
        guard let engine else { return }
        europe = await engine.europeScreen()
        var d: [String: [DestinationChoice]] = [:]
        for c in europe?.carriers ?? [] { d[c.id] = await engine.destinations(c.id) }
        destinations = d
    }

    func closeEurope() {
        europe = nil
    }

    // MARK: Colonies

    func openColony(_ id: String) async {
        colony = await engine?.colonyScreen(id)
        await refreshRoles()
    }

    func closeColony() {
        colony = nil
    }

    private func refreshActiveUnit() async {
        guard let engine, let id = activeUnitId else {
            actions = nil
            destinationPath = nil
            return
        }
        actions = await engine.unitActions(id)
        destinationPath = await engine.destinationPath(id)
    }

    /// A tile tapped on the map: choosing a goto, it shows the path
    /// there, and a second tap goes; otherwise a unit of the player's
    /// there is selected (the next one, if the active unit is there),
    /// or the active unit moves to it if it is next door.
    func tap(_ p: MapPosition) async {
        guard let snapshot, question == nil else { return }
        if choosingGoto {
            await chooseGoto(p)
            return
        }
        let tile = snapshot.map.tile(p.x, p.y)
        let mine = (tile?.unitIds ?? []).filter { snapshot.unit($0)?.ownerId == snapshot.playerId }
        // A colony of the player's opens, unless the unit is moving into it.
        if let colony = snapshot.colonies.first(where: { $0.position == p }),
           !(activeUnit?.position.map { a in Direction.allDirections.contains { let s = $0.step(a.x, a.y); return s.x == p.x && s.y == p.y } } ?? false) {
            await openColony(colony.id)
            return
        }
        if let active = activeUnit, let at = active.position, at != p,
           let d = Direction.allDirections.first(where: { let s = $0.step(at.x, at.y); return s.x == p.x && s.y == p.y }) {
            await play(.move(unitId: active.id, direction: d.javaName))
        } else if !mine.isEmpty {
            let next = activeUnitId.flatMap { mine.firstIndex(of: $0) }.map { mine[($0 + 1) % mine.count] } ?? mine[0]
            await play(.select(unitId: next))
        }
    }

    /// Leave the game for the setup screen, once the player agrees to
    /// stop it (ConnectController.newGame).
    func stopGame() {
        stopGoto()
        engine = nil
        snapshot = nil
        failure = nil
        activeUnitId = nil
        actions = nil
        destinationPath = nil
        tileMenu = nil
        tileMenuAt = nil
        tilePanel = nil
        settlementPanel = nil
        sendingUnitId = nil
        savePrompt = false
        question = nil
        pending = nil
        requests = []
        notices = []
        trade = nil
        negotiation = nil
        spiedColony = nil
        messages = []
        colony = nil
        europe = nil
        destinations = [:]
        roles = [:]
        reports = nil
        routes = nil
        renamingColonyId = nil
    }

    // MARK: Goto

    func startGoto() {
        choosingGoto = activeUnitId != nil
        gotoTarget = nil
        gotoPath = nil
    }

    func stopGoto() {
        choosingGoto = false
        draggingGoto = false
        gotoTarget = nil
        gotoPath = nil
    }

    /// The pointer rests on a tile, or has left the map: describe it,
    /// and in choosing where to go, show the way there (Java's
    /// updateGoto on the mouse moving).
    func hover(_ p: MapPosition?) async {
        guard p != hoverTile else { return }
        hoverTile = p
        guard let p, let engine else { return hoverInfo = nil }
        let info = await engine.tileInfo(p)
        if hoverTile == p { hoverInfo = info }
        if choosingGoto, !draggingGoto, let id = activeUnitId {
            let path = await engine.gotoPath(id, to: p)
            if hoverTile == p, choosingGoto { gotoTarget = p; gotoPath = path }
        }
    }

    /// A drag from the active unit is over a tile: show the way there,
    /// as Java's drag of a unit does.
    func dragGoto(to p: MapPosition) async {
        guard let engine, let id = activeUnitId else { return }
        choosingGoto = true
        draggingGoto = true
        guard p != gotoTarget else { return }
        gotoTarget = p
        let path = await engine.gotoPath(id, to: p)
        if gotoTarget == p { gotoPath = path }
    }

    /// The drag from the unit let go over a tile, or off the map: go
    /// there if there is a way, and on in the turns after.
    func dropGoto(at p: MapPosition?) async {
        guard let engine, let id = activeUnitId else { return stopGoto() }
        stopGoto()
        guard let p, await engine.gotoPath(id, to: p) != nil else { return }
        await play(.goTo(unitId: id, destination: .tile(p)))
    }

    private func chooseGoto(_ p: MapPosition) async {
        guard let engine, let id = activeUnitId else { return }
        if p == gotoTarget, gotoPath != nil {
            stopGoto()
            await play(.goTo(unitId: id, destination: .tile(p)))
            return
        }
        gotoTarget = p
        gotoPath = await engine.gotoPath(id, to: p)
    }

    /// Sail for Europe, by the way the unit would go.
    func goToEurope() async {
        guard let id = activeUnitId else { return }
        stopGoto()
        await play(.goTo(unitId: id, destination: .europe))
    }

    /// The strings in the game's language, with the rules' own.
    nonisolated static func messages(_ data: URL) throws -> MessageBundle {
        let strings = data.appendingPathComponent("strings")
        let numberRules = try NumberRules(data: Data(contentsOf: strings.appendingPathComponent("plurals.xml")))
        return MessageBundle.load(directory: strings, languageId: AppLanguage.id(data), numberRules: numberRules,
                                  rulesDirectories: ["classic", "freecol"].map {
                                      data.appendingPathComponent("rules/" + $0)
                                  })
    }
}

/// The map's images: found by key as Java's client finds them (the base
/// data, then the default rules' images), and loaded from their files
/// once each.
final class MapImageStore: @unchecked Sendable {
    let lookup: ResourceMapImages
    private var cache: [MapImage: UIImage] = [:]
    private let lock = NSLock()

    init(dataDirectory data: URL) throws {
        let manager = ResourceManager()
        if let base = try FreeColDataFile(directory: data.appendingPathComponent("base"))
            .resourceMapping(languageId: "en_US") {
            manager.setBase(base)
        }
        manager.setTc(try FreeColTcFile.resourceMapping(dataDirectory: data, id: "default", languageId: "en_US"))
        lookup = ResourceMapImages(manager)
    }

    private var composites: [String: UIImage] = [:]

    /// The picture for an image, or nil if there is none.
    func image(_ image: MapImage) -> UIImage? {
        lock.lock()
        defer { lock.unlock() }
        return loaded(image)
    }

    private func loaded(_ image: MapImage) -> UIImage? {
        if let cached = cache[image] { return cached }
        guard let resource = lookup.manager.imageResource(image.key)?.variation(image.variation),
              let url = resource.locator?.fileURL,
              let loaded = UIImage(contentsOfFile: url.path) else { return nil }
        cache[image] = loaded
        return loaded
    }

    /// The picture Java makes for a composite, made once per key and
    /// variation, as Java caches them.
    func image(_ composite: MapComposite) -> UIImage? {
        lock.lock()
        defer { lock.unlock() }
        let key = composite.key + "#" + String(composite.variation)
        if let cached = composites[key] { return cached }
        let made = render(composite.picture)
        composites[key] = made
        return made
    }

    private static let tileSize = CGSize(width: MapScene.tileWidth, height: MapScene.tileHeight)

    /// Draw a picture on a clear tile (ImageUtils and the image creators).
    private func render(_ picture: MapPicture) -> UIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let size = MapImageStore.tileSize
        switch picture {
        case let .image(image):
            // Java's image creators take every image at a tile's size.
            guard let i = loaded(image) else { return nil }
            if i.size == size && i.scale == 1 { return i }
            return UIGraphicsImageRenderer(size: size, format: format).image { context in
                context.cgContext.interpolationQuality = .high
                i.draw(in: CGRect(origin: .zero, size: size))
            }
        case let .masked(content, mask):
            guard let c = render(content), let m = render(mask) else { return nil }
            return UIGraphicsImageRenderer(size: size, format: format).image { _ in
                c.draw(at: .zero)
                m.draw(at: .zero, blendMode: .destinationIn, alpha: 1)
            }
        case let .layers(layers):
            let rendered = layers.map { (render($0.picture), CGFloat($0.opacity)) }
            return UIGraphicsImageRenderer(size: size, format: format).image { _ in
                for (image, alpha) in rendered { image?.draw(at: .zero, blendMode: .normal, alpha: alpha) }
            }
        case let .enlarged(mask):
            guard let m = render(mask) else { return nil }
            return UIGraphicsImageRenderer(size: size, format: format).image { context in
                context.cgContext.interpolationQuality = .high
                let w = size.width * 1.25, h = size.height * 1.25
                m.draw(in: CGRect(x: -(w - size.width) / 2, y: -(h - size.height) / 2, width: w, height: h))
                m.draw(at: .zero)
            }
        }
    }
}
