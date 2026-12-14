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

/// How sound an object is (Java's Constants.IntegrityType): failed,
/// fixed, or good.
public enum Integrity: Int, Sendable {
    case fail = -1
    case fixed = 0
    case good = 1

    /// Not failed (safe).
    public var isSafe: Bool { self != .fail }

    /// Good becomes fixed; the others stay (fix).
    public func fixed() -> Integrity { combine(.fixed) }

    /// The worse of the two (combine).
    public func combine(_ other: Integrity) -> Integrity {
        rawValue <= other.rawValue ? self : other
    }

    /// Java's name for it.
    public var javaName: String {
        switch self {
        case .fail: "INTEGRITY_FAIL"
        case .fixed: "INTEGRITY_FIXED"
        case .good: "INTEGRITY_GOOD"
        }
    }
}

/// What an integrity check found, one line for each problem (the lines
/// Java's checkIntegrity adds to its LogBuilder).
public final class IntegrityLog {
    public private(set) var lines: [String] = []

    public init() {}

    public func add(_ line: String) {
        lines.append(line)
    }
}
