import Testing
import Foundation
@testable import Horion

/// The rename from Calendr: settings, accounts, tokens and the disk cache move over once.
@Suite("Legacy migration")
struct LegacyMigrationTests {
    @Test func movesDataOnce() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        // a path as the name: the file is in `dir`, and not left behind in ~/Library/Preferences
        let suite = dir.appendingPathComponent("settings").path
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let oldCache = dir.appendingPathComponent("Calendr/google")
        try FileManager.default.createDirectory(at: oldCache, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: oldCache.appendingPathComponent("a@x.com.json"))

        let tokens = MemoryTokenStore()
        var removed: [String] = []
        let old: [String: Any] = ["calendr.settings.v2": Data("s".utf8), "other": 3]
        LegacyMigration.run(defaults: defaults, oldDomain: old, supportDir: dir, tokens: TokenListStub(tokens, ["a@x.com"]),
                            oldToken: { $0 == "a@x.com" ? "rt" : nil }, removeOldToken: { removed.append($0) })

        #expect(defaults.data(forKey: AppSettings.key) == Data("s".utf8))
        #expect(defaults.integer(forKey: "other") == 3)
        #expect(tokens.refreshToken(for: "a@x.com") == "rt")
        #expect(removed == ["a@x.com"])
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Horion/google/a@x.com.json").path))
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("Calendr").path))

        // second launch: nothing is copied again
        LegacyMigration.run(defaults: defaults, oldDomain: ["other": 9], supportDir: dir, tokens: tokens, oldToken: { _ in nil }, removeOldToken: { _ in })
        #expect(defaults.integer(forKey: "other") == 3)
    }

    /// Who used Calendr keeps the calendars of this Mac, also when no setting was ever saved.
    @Test(arguments: [false, true]) func calendrWithoutSettingsCountsAsUsed(used: Bool) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let suite = dir.appendingPathComponent("settings").path
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        LegacyMigration.run(defaults: defaults, oldDomain: used ? ["NSWindow Frame main": "0 0 900 700"] : nil, supportDir: dir, tokens: MemoryTokenStore(),
                            oldToken: { _ in nil }, removeOldToken: { _ in })
        #expect(defaults.object(forKey: AppSettings.key) == nil && LegacyMigration.usedBefore(defaults) == used)
    }

    /// HORION-44: a sign-in that could not be saved is tried again. What was changed in Horion since stays.
    @Test func whatFailedIsTriedAgain() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let suite = dir.appendingPathComponent("settings").path
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let tokens = MemoryTokenStore(), list = TokenListStub(tokens, ["a@example.com", "b@example.com"])
        var asked: [String] = [], removed: [String] = []
        func run() {
            LegacyMigration.run(defaults: defaults, oldDomain: ["other": 3], supportDir: dir, tokens: list,
                                oldToken: { asked.append($0); return "rt" }, removeOldToken: { removed.append($0) })
        }
        tokens.failsSaves = true
        run()
        #expect(!defaults.bool(forKey: LegacyMigration.doneKey) && removed.isEmpty, "the old sign-in stays")
        // the user goes on: one setting changes, and one account is connected again by hand
        defaults.set(4, forKey: "other")
        tokens.failsSaves = false
        tokens.save(refreshToken: "new", for: "b@example.com")
        run()
        #expect(tokens.refreshToken(for: "a@example.com") == "rt" && tokens.refreshToken(for: "b@example.com") == "new")
        #expect(removed == ["a@example.com", "b@example.com"] && defaults.bool(forKey: LegacyMigration.doneKey))
        #expect(defaults.integer(forKey: "other") == 4)
        asked = []
        run()
        #expect(asked.isEmpty, "done: not again")
    }
}

/// Reports the migrated account list (in the app it comes from the copied defaults) and stores into a MemoryTokenStore.
private final class TokenListStub: TokenStore {
    let inner: MemoryTokenStore; let list: [String]
    init(_ inner: MemoryTokenStore, _ list: [String]) { self.inner = inner; self.list = list }
    func refreshToken(for email: String) -> String? { inner.refreshToken(for: email) }
    func save(refreshToken: String, for email: String) -> Bool { inner.save(refreshToken: refreshToken, for: email) }
    func remove(_ email: String) { inner.remove(email) }
    func emails() -> [String] { list }
}
