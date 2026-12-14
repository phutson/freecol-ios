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
import FreeColIO
import FreeColServer

/// What a player may choose before a new game, as Java's start game
/// panel offers it: a nation and its advantage (PlayersTable), which
/// other nations play, and the map generator and game options
/// (OptionGroupUI), named as Java names them.
public struct NewGameSetup: Sendable {

    public struct NationChoice: Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        /// Whether the player may take it: a selectable European nation.
        public let isPlayable: Bool
        public let isEuropean: Bool
        /// Whether it plays unless left out (not "not available").
        public let playsByDefault: Bool
        /// Its own nation type, the advantage it has unless another is
        /// chosen.
        public let nationTypeId: String
    }

    public struct Advantage: Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
    }

    public enum OptionKind: Sendable, Equatable {
        case boolean
        case integer(minimum: Int, maximum: Int)
        case select([SelectItem])
        /// One of a string option's choices.
        case choice([Choice])
        /// A list of units (UnitListOption).
        case units(UnitList)
    }

    /// Something to choose, by id, with its name.
    public struct Choice: Sendable, Equatable, Hashable, Identifiable {
        public let id: String
        public let name: String

        public init(id: String, name: String) {
            self.id = id
            self.name = name
        }
    }

    /// What a member of a unit list may be, as Java's
    /// AbstractUnitOptionUI offers it: the unit types, for each the roles
    /// it may take, and the numbers.  A type or role with one choice is
    /// fixed.
    public struct UnitChoices: Sendable, Equatable {
        public let unitTypes: [Choice]
        public let roles: [String: [Choice]]
        public let minimum: Int
        public let maximum: Int
    }

    /// A unit list's choices: for each member already listed, by its
    /// option id, and for a member added (the template), if any can be.
    public struct UnitList: Sendable, Equatable {
        public let template: UnitChoices?
        public let templateId: String?
        public let members: [String: UnitChoices]
        /// A member as added, before it is changed: the template's units.
        public let newMember: GameEngine.UnitEntry?
        /// The names of the unit types and roles listed or on offer.
        public let names: [String: String]

        /// The choices for a member.
        public func choices(_ entry: GameEngine.UnitEntry) -> UnitChoices? {
            entry.optionId == templateId ? template : members[entry.optionId]
        }

        /// The name of a unit type or role.
        public func name(_ id: String) -> String {
            names[id] ?? id
        }
    }

    /// A difficulty level on offer.
    public struct Level: Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        /// Whether its settings may be changed (Java's custom level).
        public let isEditable: Bool
    }

    public struct SelectItem: Sendable, Equatable {
        public let value: Int
        public let label: String
    }

    public struct Option: Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        public let description: String
        public let kind: OptionKind
        public let value: GameEngine.OptionValue
        public let isEditable: Bool
    }

    public struct Group: Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        public let options: [Option]
        public let groups: [Group]
    }

    public let nations: [NationChoice]
    /// The advantages on offer (the visible European nation types).
    public let advantages: [Advantage]
    /// The map generator options, then the game options.
    public let groups: [Group]
    /// The difficulty levels, in order.
    public let levels: [Level]
    /// The chosen difficulty level's settings, as Java's difficulty
    /// dialog shows them: editable only for an editable level.
    public let difficulty: Group?

    /// The choices for a rule set and difficulty, with the spec's own
    /// values.
    public static func load(_ data: FreeColDataDirectory, rules: String, difficulty: String,
                            messages: MessageBundle) throws -> NewGameSetup {
        try Messages.$scopedBundle.withValue(messages) {
            let spec = try data.loadSpecification(rules, difficulty: difficulty)
            let nationOptions = NationOptions(specification: spec)
            let nations = spec.nations.compactMap { n -> NationChoice? in
                guard let id = n.id, !n.isUnknownEnemy, let state = nationOptions.nationState(n) else { return nil }
                let european = n.type?.isEuropean ?? false
                return NationChoice(id: id, name: Messages.name(n), isPlayable: european && n.isSelectable,
                                    isEuropean: european, playsByDefault: state != .notAvailable,
                                    nationTypeId: n.type?.id ?? "")
            }
            let advantages = spec.visibleEuropeanNationTypes.compactMap { t in
                t.id.map { Advantage(id: $0, name: Messages.name(t)) }
            }
            let groups = [spec.mapGeneratorOptions, spec.gameOptions].compactMap { $0.flatMap { group($0) } }
            let levels = spec.difficultyLevels.compactMap { l in
                l.id.map { Level(id: $0, name: Messages.name($0), isEditable: l.isEditable) }
            }
            let level = spec.difficultyOptionGroup(difficulty)
            return NewGameSetup(nations: nations, advantages: advantages, groups: groups, levels: levels,
                                difficulty: level.flatMap { group($0) })
        }
    }

    /// A group as the option dialogs show it, without the options they
    /// can not edit here (files, text), or nil if nothing is left.
    private static func group(_ g: OptionGroup, editable: Bool = true) -> Group? {
        guard g.isVisible, let id = g.id else { return nil }
        let editable = editable && g.isEditable
        var options: [Option] = []
        var groups: [Group] = []
        for o in g.options {
            if let sub = o as? OptionGroup {
                if let s = group(sub, editable: editable) { groups.append(s) }
            } else if let option = option(o, editable) {
                options.append(option)
            }
        }
        if options.isEmpty && groups.isEmpty { return nil }
        return Group(id: id, name: Messages.name(id), options: options, groups: groups)
    }

    private static func option(_ o: AbstractOption, _ editable: Bool) -> Option? {
        guard let id = o.id else { return nil }
        let kind: OptionKind
        let value: GameEngine.OptionValue
        switch o {
        case let b as BooleanOption:
            kind = .boolean
            value = .boolean(b.value)
        case let s as SelectOption:
            kind = .select(s.itemValues.map { item in
                let label = item.label ?? String(item.value)
                return SelectItem(value: item.value, label: s.localizedLabels ? localized(label) : label)
            })
            value = .integer(s.value)
        case let i as IntegerOption:
            kind = .integer(minimum: i.minimumValue, maximum: i.maximumValue)
            value = .integer(i.value)
        case let s as StringOption:
            // Java's combo box shows a value that is not a choice too.
            var ids = s.choices.compactMap { $0 }
            guard !ids.isEmpty else { return nil }
            if let v = s.value, !ids.contains(v) { ids.append(v) }
            kind = .choice(ids.map { Choice(id: $0, name: Messages.bestNameAndDescription($0).name) })
            value = .string(s.value ?? "")
        case let l as UnitListOption:
            let members = l.value.compactMap { $0 as? AbstractUnitOption }
            var choices: [String: UnitChoices] = [:]
            for m in members {
                if let id = m.id, let c = unitChoices(m) { choices[id] = c }
            }
            let template = l.template as? AbstractUnitOption
            let entries = members.compactMap(entry) + [template.flatMap(entry)].compactMap { $0 }
            var names: [String: String] = [:]
            for e in entries {
                names[e.unitTypeId] = Messages.name(e.unitTypeId)
                names[e.roleId] = Messages.name(e.roleId)
            }
            for c in Array(choices.values) + [template.flatMap(unitChoices)].compactMap({ $0 }) {
                for t in c.unitTypes { names[t.id] = t.name }
                for r in c.roles.values.joined() { names[r.id] = r.name }
            }
            kind = .units(UnitList(template: template.flatMap(unitChoices), templateId: template?.id,
                                   members: choices, newMember: template.flatMap(entry), names: names))
            value = .units(members.compactMap(entry))
        default:
            return nil
        }
        let description = Messages.shortDescription(id)
        return Option(id: id, name: Messages.name(id), description: description == Messages.shortDescriptionKey(id) ? "" : description,
                      kind: kind, value: value, isEditable: editable)
    }

    /// A member of a unit list as an entry.
    static func entry(_ o: AbstractUnitOption) -> GameEngine.UnitEntry? {
        guard let id = o.id, let v = o.value, let type = v.id else { return nil }
        return GameEngine.UnitEntry(optionId: id, unitTypeId: type, roleId: v.roleId ?? Specification.defaultRoleId,
                                    number: v.number)
    }

    /// What a member of a unit list may be: the unit type's choices,
    /// and for each type the role choices it may take (all of them for a
    /// type that can be equipped, else the default role), as Java's
    /// AbstractUnitOptionUI offers them once a type is chosen.
    static func unitChoices(_ o: AbstractUnitOption) -> UnitChoices? {
        guard let spec = o.specification, let typeOption = o.unitTypeOption, let number = o.numberOption else {
            return nil
        }
        let types = typeOption.choices.compactMap { $0 }
        var roles: [String: [Choice]] = [:]
        for t in types {
            guard let tid = t.id else { continue }
            var ids: [String]
            if t.hasAbility(Ability.canBeEquipped) {
                ids = (o.roleOption?.choices ?? []).compactMap { $0 }.filter { r in
                    spec.getRole(r)?.isAvailableTo([t, o.nationType]) ?? false
                }
            } else {
                ids = [Specification.defaultRoleId]
            }
            roles[tid] = ids.map { Choice(id: $0, name: Messages.name($0)) }
        }
        return UnitChoices(unitTypes: types.compactMap { t in t.id.map { Choice(id: $0, name: Messages.name(t)) } },
                           roles: roles, minimum: number.minimumValue, maximum: number.maximumValue)
    }

    /// A choice's label: its message, as Java shows it, or failing that
    /// its name, or the last word of its key (Java shows the key).
    private static func localized(_ key: String) -> String {
        let message = Messages.message(key)
        if message != key { return message }
        let name = Messages.name(key)
        if name != Messages.nameKey(key) { return name }
        let word = key.split(separator: ".").last.map(String.init) ?? key
        return word.prefix(1).uppercased() + word.dropFirst()
    }
}

extension Specification {

    /// Set an option to a value chosen before a game: a number, a check,
    /// a choice, or the units of a unit list.  A unit list's members are
    /// copies of the members they name or of its template, as Java's
    /// ListOptionUI makes them.
    public func setOption(_ id: String, _ value: GameEngine.OptionValue) {
        switch value {
        case .integer(let i): setInteger(id, i)
        case .boolean(let b): setBoolean(id, b)
        case .string(let s): option(id, as: StringOption.self)?.setValue(s)
        case .units(let entries):
            guard let list = option(id, as: UnitListOption.self) else { return }
            var listed = list.value
            var members: [AbstractOption] = []
            for e in entries {
                let source: AbstractOption?
                if let i = listed.firstIndex(where: { $0.id == e.optionId }) {
                    source = listed.remove(at: i)
                } else if e.optionId == list.template?.id {
                    source = list.template
                } else {
                    source = nil
                }
                guard let copy = source?.cloneOption() as? AbstractUnitOption else { continue }
                copy.setValue(AbstractUnit(id: e.unitTypeId, roleId: e.roleId, number: e.number))
                members.append(copy)
            }
            list.setValue(members)
        }
    }
}
