import Foundation
import HorionKit

extension GoogleStore {
    struct Cache: Codable, Sendable { var calendars: [GCalendarListEntry]; var syncs: [String: GoogleCalendarSync] }

    /// ~/Library/Application Support/Horion/google/<address>.json
    static func cacheURL(for email: String) -> URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let safe = email.map { $0.isLetter || $0.isNumber || "@._-".contains($0) ? String($0) : "_" }.joined()
        return dir.appendingPathComponent("Horion/google/\(safe).json")
    }
}

/// An account's cache file. Written off the main thread, every account's writes one after the other.
struct GoogleCacheFile: Sendable {
    let url: URL
    private static let queue = DispatchQueue(label: "horion.google.cache", qos: .utility)

    func load() -> GoogleStore.Cache? {
        guard let d = Self.queue.sync(execute: { try? Data(contentsOf: url) }) else { return nil }
        do { return try JSONDecoder().decode(GoogleStore.Cache.self, from: d) } catch { Log.error(.store, "google cache unreadable", .error(error)); return nil }
    }
    func save(_ c: GoogleStore.Cache) {
        Self.queue.async {
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(c).write(to: url, options: .atomic)
            } catch { Log.error(.store, "google cache not saved", .error(error)) }
        }
    }
    func delete() {
        Self.queue.sync {
            do { try FileManager.default.removeItem(at: url) } catch CocoaError.fileNoSuchFile {} catch { Log.error(.store, "google cache not deleted", .error(error)) }
        }
    }
    /// Returns once every write so far is on disk (quit, tests).
    static func finish() { queue.sync {} }
}

extension GoogleStore {
    /// Tests: waits until every request has come back.
    func idle() async {
        while inFlight > 0 { try? await Task.sleep(nanoseconds: 2_000_000) }
        GoogleCacheFile.finish()
    }
}
