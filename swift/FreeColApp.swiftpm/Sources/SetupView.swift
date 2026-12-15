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
import FreeColServer
import SwiftUI

/// A new game's settings, as Java's new game and start game panels
/// offer them for one player against the computer: the player's name,
/// the rules and difficulty, the player's nation and its advantage
/// (PlayersTable), which other nations play, and the map generator and
/// game options; then the saved games.
struct SetupView: View {
    @Environment(GameStore.self) private var store
    @State private var name = tr("player", "Player")
    @State private var rules = "freecol"
    @State private var difficulty = "model.difficulty.medium"
    @State private var saved = GameStore.savedGames
    @State private var importing = false
    @State private var importFailure: String?

    /// The choices on offer for the rules and difficulty, and what the
    /// player has chosen of them.
    @State private var setup: NewGameSetup?
    @State private var nationId = ""
    @State private var advantageId = ""
    @State private var plays: [String: Bool] = [:]
    @State private var values: [String: GameEngine.OptionValue] = [:]
    /// The custom difficulty level's settings, as changed.
    @State private var levelValues: [String: GameEngine.OptionValue] = [:]
    /// Settings saved under a name, one being loaded (its choices wait
    /// for the rules and difficulty to load), and one being named.
    @State private var savedSettings = SetupSettings.savedNames
    @State private var loading: SetupSettings?
    @State private var naming = false
    @State private var settingsName = ""
    /// Whether the next change of nation keeps the advantage set with it.
    @State private var keepAdvantage = false
    /// The language setting (Java's language option).
    @State private var language = AppLanguage.setting
    /// Java's "Tutorial messages" option.
    @State private var tutorial = Tutorial.isOn

    /// The languages there are translations for, each named in itself,
    /// by name.
    static let languages: [(id: String, name: String)] = {
        guard let data = GameStore.dataDirectory else { return [] }
        return AppLanguage.available(data).map { ($0, Languages.name($0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }()

    static let difficulties = [("model.difficulty.veryEasy", "Very easy"), ("model.difficulty.easy", "Easy"),
                               ("model.difficulty.medium", "Medium"), ("model.difficulty.hard", "Hard"),
                               ("model.difficulty.veryHard", "Very hard"), ("model.difficulty.custom", "Custom")]

    var body: some View {
        NavigationStack {
            Form {
                Section(tr("newPanel.newGamePanel", "New game")) {
                    TextField(tr("name", "Your name"), text: $name)
                    Picker(tr("rules", "Rules"), selection: $rules) {
                        Text(tr("mod.freecol.name", "FreeCol")).tag("freecol")
                        Text(tr("mod.classic.name", "Classic")).tag("classic")
                    }
                    Picker(tr("difficulty", "Difficulty"), selection: $difficulty) {
                        ForEach(Self.difficulties, id: \.0) { Text(tr($0.0 + ".name", $0.1)).tag($0.0) }
                    }
                    if let setup {
                        Picker(trLabel("report.highScores.nation", "Your nation"), selection: $nationId) {
                            ForEach(setup.nations.filter(\.isPlayable)) { Text($0.name).tag($0.id) }
                        }
                        Picker(tr("newPanel.nationalAdvantages", "National advantage"), selection: $advantageId) {
                            ForEach(setup.advantages) { Text($0.name).tag($0.id) }
                        }
                    }
                    Button(tr("startGame", "Start")) { Task { await start() } }
                        .disabled(name.isEmpty || setup == nil)
                }
                Section("Settings") {
                    ForEach(savedSettings, id: \.self) { name in
                        Button(name) { load(name) }
                            .contextMenu {
                                Button(tr("remove", "Delete"), role: .destructive) { deleteSettings(name) }
                            }
                    }
                    .onDelete { offsets in
                        for i in offsets { deleteSettings(savedSettings[i]) }
                    }
                    Button("Save these settings…") { settingsName = ""; naming = true }
                        .disabled(setup == nil)
                }
                if let setup {
                    Section(tr("options", "Options")) {
                        NavigationLink(tr("colopediaAction.nations.name", "Other nations")) { NationsPage(setup: setup, nationId: nationId, plays: $plays) }
                        // Java's new game panel: "Edit difficulty" for the
                        // custom level, "Show difficulty" for the others.
                        if let level = setup.difficulty {
                            let editable = setup.levels.first { $0.id == difficulty }?.isEditable ?? false
                            NavigationLink(editable ? tr("newPanel.editDifficulty", "Edit difficulty") : tr("newPanel.showDifficulty", "Show difficulty")) {
                                OptionsPage(group: level, values: $levelValues)
                            }
                        }
                        ForEach(setup.groups) { group in
                            NavigationLink(group.name) { OptionsPage(group: group, values: $values) }
                        }
                    }
                }
                Section {
                    Picker(tr("model.option.languageOption.name", "Language"), selection: Binding(
                        get: { language },
                        set: { id in language = id; Task { await store.setLanguage(id) } })) {
                        Text(tr("clientOptions.gui.languageOption.autoDetectLanguage", "Automatic"))
                            .tag(Languages.automatic)
                        ForEach(Self.languages, id: \.id) { Text($0.name).tag($0.id) }
                    }
                    Toggle(tr("model.option.guiShowTutorial.name", "Tutorial messages"),
                           isOn: Binding(get: { tutorial }, set: { tutorial = $0; Tutorial.isOn = $0 }))
                }
                Section(tr("clientOptions.savegames.name", "Saved games")) {
                    ForEach(saved, id: \.self) { url in
                        HStack {
                            Button(url.deletingPathExtension().lastPathComponent) { Task { await store.load(url) } }
                                .buttonStyle(.borderless)
                            Spacer()
                            // To Files, iCloud Drive or another device.
                            ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Share \(url.deletingPathExtension().lastPathComponent)")
                        }
                    }
                    .onDelete { offsets in
                        for i in offsets { try? FileManager.default.removeItem(at: saved[i]) }
                        saved = GameStore.savedGames
                    }
                    Button("Import from Files…") { importing = true }
                }
                Section {
                    Button("Play the sample game") { Task { await store.loadSample() } }
                    Button("Sound…") { store.soundSettingsShown = true }
                }
            }
            .frame(maxWidth: 500)
            .frame(maxWidth: .infinity)
            .scrollContentBackground(.hidden)
            .background(Color.black)
            .toolbar(.hidden, for: .navigationBar)
        }
        .task(id: rules + " " + difficulty) {
            setup = nil
            setup = await GameStore.newGameSetup(rules: rules, difficulty: difficulty)
            // Settings being loaded, or Java's defaults: the first nation
            // free to take, its own advantage, the usual nations
            // playing, the rules' options.
            if let s = loading, s.rules == rules, s.difficulty == difficulty {
                loading = nil
                keepAdvantage = s.nationId != nationId
                nationId = s.nationId
                advantageId = s.advantageId
                plays = s.plays
                values = s.optionValues
                levelValues = s.levelValues ?? [:]
            } else {
                let first = setup?.nations.first { $0.isPlayable && $0.playsByDefault }
                nationId = first?.id ?? ""
                advantageId = first?.nationTypeId ?? ""
                plays = [:]
                values = [:]
                levelValues = [:]
            }
        }
        .onChange(of: nationId) { _, id in
            // A nation chosen comes with its own advantage (PlayersTable);
            // not one set with the rest of saved settings.
            if keepAdvantage {
                keepAdvantage = false
                return
            }
            guard let n = setup?.nations.first(where: { $0.id == id }) else { return }
            advantageId = n.nationTypeId
        }
        .alert("Save these settings", isPresented: $naming) {
            TextField(tr("name", "Name"), text: $settingsName)
            Button(tr("save", "Save")) { saveSettings() }
            Button(tr("cancel", "Cancel"), role: .cancel) {}
        } message: {
            Text("The rules, difficulty (with a custom level's settings), nation, advantage, other nations and options.")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            do {
                try GameStore.importGame(try result.get())
                saved = GameStore.savedGames
            } catch {
                importFailure = error.localizedDescription
            }
        }
        .alert(importFailure ?? "", isPresented: Binding(get: { importFailure != nil }, set: { if !$0 { importFailure = nil } })) {
            Button(tr("ok", "OK")) {}
        }
    }

    private var currentSettings: SetupSettings {
        SetupSettings(rules: rules, difficulty: difficulty, nationId: nationId, advantageId: advantageId,
                      plays: plays, optionValues: values, levelValues: levelValues)
    }

    private func saveSettings() {
        let name = settingsName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        currentSettings.save(as: name)
        savedSettings = SetupSettings.savedNames
    }

    private func load(_ name: String) {
        guard let s = SetupSettings.load(name) else { return }
        if s.rules == rules && s.difficulty == difficulty {
            // The choices on offer stay; only the player's change.
            keepAdvantage = s.nationId != nationId
            nationId = s.nationId
            advantageId = s.advantageId
            plays = s.plays
            values = s.optionValues
            levelValues = s.levelValues ?? [:]
        } else {
            loading = s
            rules = s.rules
            difficulty = s.difficulty
        }
    }

    private func deleteSettings(_ name: String) {
        SetupSettings.delete(name)
        savedSettings = SetupSettings.savedNames
    }

    private func start() async {
        guard let setup else { return }
        var states: [String: NationOptions.NationState] = [:]
        for n in setup.nations where n.id != nationId {
            guard let on = plays[n.id], on != n.playsByDefault else { continue }
            states[n.id] = on ? (n.isPlayable ? .available : .aiOnly) : .notAvailable
        }
        let choices = NewGameChoices(nationId: nationId, nationTypeId: advantageId, nationStates: states)
        await store.newGame(playerName: name, rules: rules, difficulty: difficulty, options: values,
                            levelOptions: levelValues, choices: choices)
    }
}

/// Which other nations play (the availability column of Java's table).
struct NationsPage: View {
    let setup: NewGameSetup
    let nationId: String
    @Binding var plays: [String: Bool]

    var body: some View {
        Form {
            Section("European nations") {
                ForEach(setup.nations.filter { $0.isEuropean && $0.id != nationId }) { row($0) }
            }
            Section("Native nations") {
                ForEach(setup.nations.filter { !$0.isEuropean }) { row($0) }
            }
        }
        .navigationTitle(tr("colopediaAction.nations.name", "Other nations"))
    }

    private func row(_ n: NewGameSetup.NationChoice) -> some View {
        CheckRow(title: n.name, isOn: Binding(get: { plays[n.id] ?? n.playsByDefault }, set: { plays[n.id] = $0 }))
    }
}

/// A group of options, as Java's option dialogs show it: each option
/// with its control, and the groups within it.
struct OptionsPage: View {
    let group: NewGameSetup.Group
    @Binding var values: [String: GameEngine.OptionValue]

    var body: some View {
        Form {
            if !group.options.isEmpty {
                Section { ForEach(group.options) { OptionRow(option: $0, values: $values) } }
            }
            ForEach(group.groups) { sub in
                Section(sub.name) {
                    ForEach(sub.options) { OptionRow(option: $0, values: $values) }
                    ForEach(sub.groups) { g in
                        NavigationLink(g.name) { OptionsPage(group: g, values: $values) }
                    }
                }
            }
        }
        .navigationTitle(group.name)
        .toolbar {
            Button(tr("revertToDefaults", "Defaults")) {
                for o in Self.all(group) { values[o.id] = nil }
            }
        }
    }

    static func all(_ g: NewGameSetup.Group) -> [NewGameSetup.Option] {
        g.options + g.groups.flatMap(all)
    }
}

/// One option's control: a check, a choice, or a number.
struct OptionRow: View {
    let option: NewGameSetup.Option
    @Binding var values: [String: GameEngine.OptionValue]

    private var value: GameEngine.OptionValue { values[option.id] ?? option.value }

    @State private var explaining = false

    var body: some View {
        HStack {
            // Borderless, so a tap on the row is not also a tap on the
            // info button beside it.
            control
                .buttonStyle(.borderless)
                .disabled(!option.isEditable)
                .help(option.description)
                .accessibilityHint(option.description)
            // What the option does, as Java's tooltip says, for a click
            // or a tap: an iPad has no hover.
            if !option.description.isEmpty {
                Button { explaining = true } label: { Image(systemName: "info.circle") }
                    .buttonStyle(.borderless)
                    .help(option.description)
                    .accessibilityLabel("About \(option.name)")
                    .popover(isPresented: $explaining) {
                        Text(option.description)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(idealWidth: 320)
                            .padding()
                            .presentationCompactAdaptation(.popover)
                    }
            }
        }
    }

    @ViewBuilder private var control: some View {
        switch option.kind {
        case .boolean:
            CheckRow(title: option.name, isOn: Binding(get: {
                if case .boolean(let b) = value { b } else { false }
            }, set: { set(.boolean($0)) }))
        case .select(let items):
            Picker(option.name, selection: Binding(get: { integer }, set: { set(.integer($0)) })) {
                ForEach(items, id: \.value) { Text($0.label).tag($0.value) }
            }
        case .choice(let items):
            Picker(option.name, selection: Binding(get: {
                if case .string(let s) = value { s } else { "" }
            }, set: { set(.string($0)) })) {
                ForEach(items) { Text($0.name).tag($0.id) }
            }
        case .units(let list):
            NavigationLink {
                UnitListPage(option: option, list: list, values: $values)
            } label: {
                LabeledContent(option.name, value: UnitListPage.summary(units, list))
            }
        case .integer(let minimum, let maximum):
            LabeledContent(option.name) {
                HStack {
                    TextField(option.name, value: Binding(get: { integer }, set: {
                        set(.integer(min(max($0, minimum), maximum)))
                    }), format: .number.grouping(.never))
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 90)
                    .labelsHidden()
                    Stepper(option.name, value: Binding(get: { integer }, set: { set(.integer($0)) }),
                            in: minimum...maximum)
                        .labelsHidden()
                }
            }
        }
    }

    private var integer: Int {
        if case .integer(let i) = value { i } else { 0 }
    }

    private var units: [GameEngine.UnitEntry] {
        if case .units(let u) = value { u } else { [] }
    }

    private func set(_ v: GameEngine.OptionValue) {
        values[option.id] = v == option.value ? nil : v
    }
}

/// A unit list's members, as Java's ListOptionUI shows them: each a
/// number of units of a type in a role, which may be changed, removed or
/// moved, and members added from the list's template.
struct UnitListPage: View {
    let option: NewGameSetup.Option
    let list: NewGameSetup.UnitList
    @Binding var values: [String: GameEngine.OptionValue]

    private var members: [GameEngine.UnitEntry] {
        if case .units(let u) = values[option.id] ?? option.value { u } else { [] }
    }

    private func set(_ members: [GameEngine.UnitEntry]) {
        let v = GameEngine.OptionValue.units(members)
        values[option.id] = v == option.value ? nil : v
    }

    /// "60 King's regulars (Infantry), 30 Artillery", or "None".
    static func summary(_ members: [GameEngine.UnitEntry], _ list: NewGameSetup.UnitList) -> String {
        members.isEmpty ? tr("none", "None") : members.map { label($0, list) }.joined(separator: ", ")
    }

    static func label(_ e: GameEngine.UnitEntry, _ list: NewGameSetup.UnitList) -> String {
        let type = list.name(e.unitTypeId)
        return e.roleId == "model.role.default" ? "\(e.number) \(type)" : "\(e.number) \(type) (\(list.name(e.roleId)))"
    }

    var body: some View {
        Form {
            Section {
                ForEach(Array(members.enumerated()), id: \.offset) { index, member in
                    if let choices = list.choices(member) {
                        UnitMemberRow(member: member, choices: choices, list: list, editable: option.isEditable) { changed in
                            var all = members
                            all[index] = changed
                            set(all)
                        }
                    }
                }
                .onDelete { offsets in
                    var all = members
                    all.remove(atOffsets: offsets)
                    set(all)
                }
                .onMove { from, to in
                    var all = members
                    all.move(fromOffsets: from, toOffset: to)
                    set(all)
                }
                .deleteDisabled(!option.isEditable)
                .moveDisabled(!option.isEditable)
            } footer: {
                if !option.description.isEmpty { Text(option.description) }
            }
            if option.isEditable, let new = list.newMember {
                Button("Add units") { set(members + [new]) }
            }
        }
        .navigationTitle(option.name)
        .toolbar {
            if option.isEditable && !members.isEmpty { EditButton() }
        }
    }
}

/// One member of a unit list: how many, of which type, in which role.
/// A type or role with one choice is fixed, as in Java.
struct UnitMemberRow: View {
    let member: GameEngine.UnitEntry
    let choices: NewGameSetup.UnitChoices
    let list: NewGameSetup.UnitList
    let editable: Bool
    let change: (GameEngine.UnitEntry) -> Void

    /// The roles the type may take, and the member's own if not one.
    private var roles: [NewGameSetup.Choice] {
        let roles = choices.roles[member.unitTypeId] ?? []
        if roles.contains(where: { $0.id == member.roleId }) { return roles }
        return [NewGameSetup.Choice(id: member.roleId, name: list.name(member.roleId))] + roles
    }

    var body: some View {
        VStack(alignment: .leading) {
            if choices.unitTypes.count > 1 && editable {
                Picker(tr("model.tradeItem.unit.name", "Unit"), selection: Binding(get: { member.unitTypeId }, set: { type in
                    var m = member
                    m.unitTypeId = type
                    // As Java's role box: the new type's roles, keeping
                    // the role if it may still take it.
                    let roles = choices.roles[type] ?? []
                    if !roles.contains(where: { $0.id == m.roleId }) { m.roleId = roles.first?.id ?? m.roleId }
                    change(m)
                })) {
                    ForEach(choices.unitTypes) { Text($0.name).tag($0.id) }
                }
            } else {
                LabeledContent(tr("model.tradeItem.unit.name", "Unit"), value: list.name(member.unitTypeId))
            }
            if roles.count > 1 && editable {
                Picker(tr("model.role.name", "Role"), selection: Binding(get: { member.roleId }, set: { role in
                    var m = member
                    m.roleId = role
                    change(m)
                })) {
                    ForEach(roles) { Text($0.name).tag($0.id) }
                }
            } else if member.roleId != "model.role.default" {
                LabeledContent(tr("model.role.name", "Role"), value: list.name(member.roleId))
            }
            LabeledContent(tr("number", "Number")) {
                HStack {
                    TextField(tr("number", "Number"), value: Binding(get: { member.number }, set: { n in
                        var m = member
                        m.number = min(max(n, choices.minimum), choices.maximum)
                        change(m)
                    }), format: .number.grouping(.never))
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 70)
                    .labelsHidden()
                    Stepper(tr("number", "Number"), value: Binding(get: { member.number }, set: { n in
                        var m = member
                        m.number = n
                        change(m)
                    }), in: choices.minimum...max(choices.minimum, choices.maximum))
                    .labelsHidden()
                }
            }
            .disabled(!editable || choices.maximum <= choices.minimum)
        }
        .padding(.vertical, 2)
    }
}

/// The setup screen's choices saved under a name, as a JSON file in the
/// app's own support folder (Java's option dialogs save to a file).
struct SetupSettings: Codable, Equatable {
    var rules: String
    var difficulty: String
    var nationId: String
    var advantageId: String
    var plays: [String: Bool]
    var integers: [String: Int]
    var booleans: [String: Bool]
    /// Options of other kinds (choices and unit lists); missing in
    /// settings saved before there were any.
    var others: [String: GameEngine.OptionValue]?
    /// The custom difficulty level's settings.
    var levelValues: [String: GameEngine.OptionValue]?

    init(rules: String, difficulty: String, nationId: String, advantageId: String, plays: [String: Bool],
         optionValues: [String: GameEngine.OptionValue], levelValues: [String: GameEngine.OptionValue]) {
        self.rules = rules
        self.difficulty = difficulty
        self.nationId = nationId
        self.advantageId = advantageId
        self.plays = plays
        var integers: [String: Int] = [:], booleans: [String: Bool] = [:], others: [String: GameEngine.OptionValue] = [:]
        for (id, value) in optionValues {
            switch value {
            case .integer(let i): integers[id] = i
            case .boolean(let b): booleans[id] = b
            default: others[id] = value
            }
        }
        self.integers = integers
        self.booleans = booleans
        self.others = others.isEmpty ? nil : others
        self.levelValues = levelValues.isEmpty ? nil : levelValues
    }

    var optionValues: [String: GameEngine.OptionValue] {
        integers.mapValues { .integer($0) }.merging(booleans.mapValues { .boolean($0) }) { a, _ in a }
            .merging(others ?? [:]) { a, _ in a }
    }

    static var folder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = support.appendingPathComponent("Settings", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func url(_ name: String) -> URL {
        // A name is a file name: no folders in it.
        folder.appendingPathComponent(name.replacingOccurrences(of: "/", with: "-")).appendingPathExtension("json")
    }

    /// The names of the saved settings, in order.
    static var savedNames: [String] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "json" }.map { $0.deletingPathExtension().lastPathComponent }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func save(as name: String) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(self) { try? data.write(to: Self.url(name), options: .atomic) }
    }

    static func load(_ name: String) -> SetupSettings? {
        (try? Data(contentsOf: url(name))).flatMap { try? JSONDecoder().decode(SetupSettings.self, from: $0) }
    }

    static func delete(_ name: String) {
        try? FileManager.default.removeItem(at: url(name))
    }
}
