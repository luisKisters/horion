import Foundation

/// One-time move of a user's data from the app's former name (Calendr, bundle ID com.luiskisters.calendr) to Horion.
/// The bundle ID change gives the app a fresh defaults domain, so without this settings, the Google account list,
/// the Keychain refresh tokens and the Application Support cache would all be orphaned.
/// Calendar and Contacts permission (TCC) is keyed by bundle ID and cannot be carried over: macOS asks again.
enum LegacyMigration {
    static let oldBundleID = "com.luiskisters.calendr"
    static let oldKeychainService = "com.luiskisters.calendr.google"
    static let oldSupportFolder = "Calendr"
    static let doneKey = "horion.migratedFromCalendr"
    /// Calendr ran here. It saved its settings only when one was changed, so a user may have none to move.
    static let usedKey = "horion.usedCalendr"
    /// Horion has settings here, or Calendr was used: also when no setting was ever saved.
    static func usedBefore(_ d: UserDefaults) -> Bool { d.object(forKey: AppSettings.key) != nil || d.bool(forKey: usedKey) }
    /// Defaults keys whose name carried the old prefix.
    static let renamedKeys = ["calendr.settings.v2": AppSettings.key]

    /// Runs until it worked once per user; later launches return straight away. A sign-in that was not saved is tried again at the next
    /// launch. The cache folder is not: Horion has read the events anew by then.
    static func run(defaults: UserDefaults = .standard,
                    oldDomain: [String: Any]? = UserDefaults.standard.persistentDomain(forName: oldBundleID),
                    supportDir: URL? = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
                    tokens: TokenStore = KeychainTokenStore(),
                    oldToken: (String) -> String? = KeychainTokenStore(service: oldKeychainService).refreshToken,
                    removeOldToken: (String) -> Void = KeychainTokenStore(service: oldKeychainService).deleteToken) {
        guard !defaults.bool(forKey: doneKey) else { return }
        var keys = 0, moved = 0, failed = 0, folder = false
        defer {
            if failed == 0 { defaults.set(true, forKey: doneKey) }
            Log.notice(.migration, failed == 0 ? "calendr migration done" : "calendr migration not complete", .n("keys", keys), .n("tokens", moved), .n("tokens-failed", failed), .flag("folder", folder))
        }

        if oldDomain?.isEmpty == false { defaults.set(true, forKey: usedKey) }
        // 1. defaults: copy what the new domain does not have yet
        for (k, v) in oldDomain ?? [:] {
            let key = renamedKeys[k] ?? k
            if defaults.object(forKey: key) == nil { defaults.set(v, forKey: key); keys += 1 }
        }

        // 2. Keychain: re-save each account's refresh token under the new service (macOS may ask once to allow access)
        for email in tokens.emails() {
            // connected again meanwhile: the old one has no use
            if tokens.refreshToken(for: email) != nil { removeOldToken(email); continue }
            guard let rt = oldToken(email) else { continue }
            guard tokens.save(refreshToken: rt, for: email) else { failed += 1; Log.error(.migration, "calendr token not saved", .id(email)); continue }
            removeOldToken(email); moved += 1
        }

        // 3. Application Support/Calendr → Application Support/Horion
        if let dir = supportDir {
            let old = dir.appendingPathComponent(oldSupportFolder), new = dir.appendingPathComponent("Horion")
            let fm = FileManager.default
            if fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) {
                do { try fm.moveItem(at: old, to: new); folder = true } catch { Log.error(.migration, "calendr folder not moved", .error(error)) }
            }
        }
    }
}
