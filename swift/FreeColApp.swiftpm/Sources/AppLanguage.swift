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
import Foundation

/// The language the game is played in: Java's language option, chosen
/// on the setup screen, or (automatically) the best of FreeCol's
/// translations for the device's languages.
enum AppLanguage {
    private static let settingKey = "language"

    /// The setting: an id ("de", "pt_BR") or Languages.automatic.
    static var setting: String {
        get { UserDefaults.standard.string(forKey: settingKey) ?? Languages.automatic }
        set { UserDefaults.standard.set(newValue, forKey: settingKey) }
    }

    /// The languages there are translations for.
    static func available(_ data: URL) -> [String] {
        Languages.ids(directory: data.appendingPathComponent("strings"))
    }

    /// The language id to load.
    static func id(_ data: URL) -> String {
        let available = available(data)
        let setting = setting
        if setting != Languages.automatic, available.contains(setting) { return setting }
        return Languages.best(preferred: Locale.preferredLanguages, available: available)
    }
}

/// Java's client option "Tutorial messages" (guiShowTutorial), on
/// unless turned off.
enum Tutorial {
    private static let key = "tutorial"
    static var isOn: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

/// FreeCol's text for a key, in the game's language; the English given
/// (or the key) if FreeCol has no such key.  The app's own words are
/// FreeCol's where it has them, so they come translated.
func tr(_ key: String, _ english: String? = nil) -> String {
    Messages.containsKey(key) ? Messages.message(key) : (english ?? key)
}

/// FreeCol's text for a key with its values filled in ("%number%").
func tr(_ key: String, _ values: [String: String], _ english: String? = nil) -> String {
    guard Messages.containsKey(key) else {
        var text = english ?? key
        for (k, v) in values { text = text.replacingOccurrences(of: k, with: v) }
        return text
    }
    var template = StringTemplate.template(key)
    // Whole numbers as amounts, which choose plurals.
    for (k, v) in values.sorted(by: { $0.key < $1.key }) {
        template = Int(v).map { template.addAmount(k, $0) } ?? template.addName(k, v)
    }
    return Messages.message(template) ?? key
}

/// FreeCol's text for a label key, without its closing colon
/// ("Nation:" as "Nation"), for use as a title.
func trLabel(_ key: String, _ english: String) -> String {
    guard Messages.containsKey(key) else { return english }
    var text = Messages.message(key)
    while let last = text.last, last == ":" || last == "：" || last == " " { text.removeLast() }
    return text
}
