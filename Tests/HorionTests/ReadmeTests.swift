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

    /// The table rows under `heading`, up to the next heading of the same or a higher level, as cells. Header and separator
    /// rows have no code span in their first cell and are left out.
    static func rows(_ heading: String, in path: String = "README.md") throws -> [[String]] {
        let lines = try file(path).components(separatedBy: "\n")
        guard let start = lines.firstIndex(of: heading) else { return [] }
        func level(_ l: String) -> Int { let n = l.prefix { $0 == "#" }.count; return l.dropFirst(n).hasPrefix(" ") ? n : 0 }
        let end = lines[(start + 1)...].firstIndex { (1...level(heading)).contains(level($0)) } ?? lines.endIndex
        return lines[(start + 1)..<end].filter { $0.hasPrefix("| `") }
            .map { $0.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) } }
    }

    /// The code spans in a cell: "`J` `→`" is ["J", "→"], "`` ` ``" is ["`"].
    static func caps(_ cell: String) throws -> [String] {
        cell.matches(of: try Regex("``\\s(.+?)\\s``|`([^`]+)`")).compactMap { m in
            (1..<m.output.count).lazy.compactMap { m.output[$0].substring.map(String.init) }.first
        }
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

    /// The keys come from `GlobalShortcut`; the labels are the row titles of Settings → Shortcuts → From any app, written here.
    static let globals: [(GlobalShortcut, String)] = [(.menuDefault, "Open the menu bar menu"), (.appDefault, "Show or hide Horion"),
                                                      (.joinDefault, "Join a call")]
    /// "Not on the ? sheet": what each row's key must do.
    static let extra: [String: ShortcutAction] = ["Search events": .searchEvents, "Show or hide the right column": .toggleRightColumn,
                                                  "Join the call of the right column's lead card": .joinCall, "Refresh calendars": .refresh,
                                                  "Bring Horion to the front": .mainWindow]

    @Test func everyShortcutOfTheSheetAndEveryGlobalKeyHasItsRow() throws {
        let rows = try Self.rows("## Shortcuts")
        #expect(rows.count > 20)
        let expected = ShortcutsSheet.all.flatMap(\.1) + Self.globals.map { ($0.0.display, $0.1) }
        for (keys, label) in expected {
            // the action may carry a note in brackets: "Today (…)"
            let found = try rows.contains { try Self.caps($0[0]) == keys.components(separatedBy: "  ") && ($0[1] == label || $0[1].hasPrefix(label + " (")) }
            #expect(found, "README.md has no shortcut row \(keys) | \(label)")
        }
    }

    @Test func everyKeyInTheShortcutTablesDoesWhatItsRowSays() throws {
        let global = Set(Self.globals.map(\.0.display))
        for row in try Self.rows("## Shortcuts") {
            for cap in try Self.caps(row[0]) where !global.contains(cap) {
                #expect(ShortcutResolver.resolve(Self.input(cap), textFocused: false) != nil, "README.md lists \(cap), which no shortcut takes")
            }
        }
        let extra = try Self.rows("### Not on the ? sheet")
        #expect(Set(extra.map { $0[1] }) == Set(Self.extra.keys))
        for row in extra {
            #expect(try ShortcutResolver.resolve(Self.input(Self.caps(row[0])[0]), textFocused: false) == Self.extra[row[1]], "\(row)")
        }
    }

    @Test func tourListIsTheToursTheAppRuns() throws {
        let source = try Self.file("Sources/Horion/Headless/Walkthrough.swift")
        let code = Set(source.matches(of: try Regex("case (?:nil, )?\"([a-z0-9-]+)\":")).compactMap { $0.output[1].substring.map(String.init) })
        let readme = Set(try Self.rows("### Tours").compactMap { try Self.caps($0[0]).first })
        #expect(code.count >= 20)
        #expect(readme == code)
    }
}
