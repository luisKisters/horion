import Testing
import Foundation
import HorionKit
@testable import Horion

/// The README's shortcut tables and tour list come from the code. These tests fail when the two drift apart.
@MainActor
@Suite("README matches the code")
struct ReadmeTests {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static func file(_ path: String) throws -> String { try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) }

    /// The lines under `heading`, up to the next heading of the same or a higher level.
    static func section(_ heading: String, of text: String) -> [String] {
        let lines = text.components(separatedBy: "\n")
        guard let start = lines.firstIndex(of: heading) else { return [] }
        func level(_ l: String) -> Int { let n = l.prefix { $0 == "#" }.count; return l.dropFirst(n).hasPrefix(" ") ? n : 0 }
        let end = lines[(start + 1)...].firstIndex { (1...level(heading)).contains(level($0)) } ?? lines.endIndex
        return Array(lines[(start + 1)..<end])
    }

    /// The cells of a table row; nil for text, the header row and the separator row.
    static func cells(_ line: String) -> [String]? {
        guard line.hasPrefix("| "), !line.hasPrefix("| Key |"), !line.hasPrefix("| Tour |") else { return nil }
        return line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// The code spans in a cell: "`J` `→`" is ["J", "→"], "`` ` ``" is ["`"].
    static func caps(_ cell: String) throws -> [String] {
        try Regex("``\\s(.+?)\\s``|`([^`]+)`").captures(in: cell)
    }

    /// The README form of one key or one row of the ? sheet: each key in its own code span.
    static func cell(_ keys: String) -> String {
        keys.components(separatedBy: "  ").map { $0.contains("`") ? "`` \($0) ``" : "`\($0)`" }.joined(separator: " ")
    }

    /// A cap as the key router gets it: modifier glyphs first, then the key.
    static func input(_ cap: String) -> KeyInput {
        let mods = cap.prefix { "⌃⌥⇧⌘".contains($0) }
        let key = String(cap.dropFirst(mods.count))
        let codes: [String: UInt16] = ["→": ShortcutResolver.keyRight, "←": ShortcutResolver.keyLeft, "↑": ShortcutResolver.keyUp,
                                       "↓": ShortcutResolver.keyDown, "⇥": ShortcutResolver.keyTab, "↩": ShortcutResolver.keyReturn,
                                       "⌫": ShortcutResolver.keyDelete, "esc": ShortcutResolver.keyEscape]
        return KeyInput(characters: codes[key] == nil ? key.lowercased() : "", keyCode: codes[key] ?? 0, command: mods.contains("⌘"),
                        option: mods.contains("⌥"), control: mods.contains("⌃"), shift: mods.contains("⇧"))
    }

    static let globals: [(GlobalShortcut, String)] = [(.menuDefault, "Open the menu bar menu"), (.appDefault, "Show or hide Horion"),
                                                      (.joinDefault, "Join a call")]

    static func shortcutRows() throws -> [[String]] {
        section("## Shortcuts", of: try file("README.md")).compactMap(cells)
    }

    @Test func everyShortcutOfTheSheetAndEveryGlobalKeyHasItsRow() throws {
        let rows = try Self.shortcutRows()
        let expected = ShortcutsSheet.all.flatMap(\.1).map { (Self.cell($0.0), $0.1) } + Self.globals.map { (Self.cell($0.0.display), $0.1) }
        for (keys, label) in expected {
            // the action may carry a note in brackets: "Today (…)"
            let found = rows.contains { $0.count >= 2 && $0[0] == keys && ($0[1] == label || $0[1].hasPrefix(label + " (")) }
            #expect(found, "README.md has no shortcut row \(keys) | \(label)")
        }
    }

    @Test func everyKeyInTheShortcutTablesDoesSomething() throws {
        let rows = try Self.shortcutRows()
        #expect(rows.count > 20)
        let global = Set(Self.globals.map(\.0.display))
        for row in rows {
            for cap in try Self.caps(row[0]) where !global.contains(cap) {
                #expect(ShortcutResolver.resolve(Self.input(cap), textFocused: false) != nil, "README.md lists \(cap), which no shortcut takes")
            }
        }
    }

    @Test func tourListIsTheToursTheAppRuns() throws {
        let source = try Self.file("Sources/Horion/Headless/Walkthrough.swift")
        let code = Set(source.matches(of: try Regex("case (?:nil, )?\"([a-z0-9-]+)\":")).compactMap { $0.output[1].substring.map(String.init) })
        let readme = Set(try Self.section("### Tours", of: Self.file("README.md")).compactMap(Self.cells).compactMap { try Self.caps($0[0]).first })
        #expect(code.count >= 20)
        #expect(readme == code)
    }
}

private extension Regex<AnyRegexOutput> {
    /// The first non-empty capture of each match.
    func captures(in s: String) -> [String] {
        s.matches(of: self).compactMap { m in (1..<m.output.count).lazy.compactMap { m.output[$0].substring.map(String.init) }.first }
    }
}
