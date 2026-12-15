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

/// The languages the game can be played in (LanguageOption and
/// FreeColDirectories.getLanguageIdList), and the choice of one for a
/// device's languages.
public enum Languages {

    /// The automatic choice (Messages.AUTOMATIC).
    public static let automatic = "automatic"

    /// The language ids of the message files in a directory, sorted:
    /// "en" for FreeColMessages.properties, none for qqq (which only
    /// explains the keys), and the rest as named ("de", "pt_BR",
    /// "zh-hant").
    public static func ids(directory: URL) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.compactMap(id(fileName:)).sorted()
    }

    /// The language id of a message file name, or nil if it is not one
    /// (FreeColDirectories.getLanguageId).
    public static func id(fileName name: String) -> String? {
        let prefix = "FreeColMessages", suffix = ".properties"
        guard name.hasPrefix(prefix), name.hasSuffix(suffix), name.count >= prefix.count + suffix.count else {
            return nil
        }
        let id = String(name.dropFirst(prefix.count).dropLast(suffix.count))
        if id.isEmpty { return "en" }
        if id == "_qqq" { return nil }
        return id.hasPrefix("_") ? String(id.dropFirst()) : id
    }

    /// The best of the available ids for the device's preferred
    /// languages (Locale.preferredLanguages: "de-DE", "pt-BR",
    /// "zh-Hans-CN"), first to last; English if none is available.
    ///
    /// Java's automatic choice takes the default locale as it is, so it
    /// finds no file for Italian in the United States (it_US), as
    /// FreeCol's Italian is it_IT.  Here a language is matched with its
    /// region if there is a file for it, else the language alone, else
    /// any file for the language.  Chinese is told apart by script
    /// (zh-hant for traditional, zh_CN for simplified), Serbian is
    /// FreeCol's Cyrillic (sr-ec), and Belarusian its Taraškievica
    /// (be-tarask).
    public static func best(preferred: [String], available: [String]) -> String {
        let set = Set(available)
        for p in preferred {
            let parts = p.replacingOccurrences(of: "_", with: "-").split(separator: "-").map(String.init)
            guard let first = parts.first?.lowercased() else { continue }
            let script = parts.dropFirst().first { $0.count == 4 }?.lowercased()
            let region = parts.dropFirst().first { $0.count == 2 || ($0.count == 3 && Int($0) != nil) }?
                .uppercased()
            var special: [String] = []
            switch first {
            case "zh":
                let traditional = script == "hant" || (script == nil && ["TW", "HK", "MO"].contains(region ?? ""))
                special = traditional ? ["zh-hant"] : ["zh_CN"]
            case "sr": special = ["sr-ec"]
            case "be": special = ["be-tarask"]
            case "no": special = ["nb_NO"]
            default: break
            }
            if let s = special.first(where: set.contains) { return s }
            if let region, set.contains(first + "_" + region) { return first + "_" + region }
            if set.contains(first) { return first }
            let forLanguage = available.filter { $0 == first || $0.hasPrefix(first + "_") }.sorted()
            if let any = forLanguage.first { return any }
        }
        return "en"
    }

    /// Java's names for languages Java's own locales do not name.
    private static let extraNames: [String: String] = [
        "arz": "\u{0645}\u{0635}\u{0631}\u{064A}",
        "hsb": "Serb\u{0161}\u{0107}ina",
        "nds": "Plattd\u{00FC}\u{00FC}tsch",
        "pms": "Piemont\u{00E9}s",
        "be-tarask": "\u{0411}\u{0435}\u{043B}\u{0430}\u{0440}\u{0443}\u{0441}\u{043A}\u{0430}\u{044F} "
            + "(\u{0442}\u{0430}\u{0440}\u{0430}\u{0448}\u{043A}\u{0435}\u{0432}\u{0456}\u{0446}\u{0430})",
    ]

    /// A language's name in that language, capitalized (as
    /// LanguageOption.Language shows it).
    public static func name(_ id: String) -> String {
        if let extra = extraNames[id] { return extra }
        let identifier: String
        switch id {
        case "zh-hant": identifier = "zh_Hant"
        case "zh_CN": identifier = "zh_Hans_CN"
        case "sr-ec": identifier = "sr_Cyrl"
        default: identifier = id
        }
        let locale = Locale(identifier: identifier)
        guard let name = locale.localizedString(forIdentifier: identifier), !name.isEmpty else { return id }
        return name.prefix(1).uppercased(with: locale) + name.dropFirst()
    }
}
