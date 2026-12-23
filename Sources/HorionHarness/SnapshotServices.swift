import AppKit
import HorionKit
@testable import Horion

/// Snapshot states of the SERVICES area (v4 Phase 8) on the v4 fixture: Settings → Contacts and Settings → Accounts.
@MainActor
enum SnapshotServices {
    static let states = ["v4-contacts", "v4-settings-accounts", "settings-shortcuts", "sync-behind"]
    /// States that need the demo Google account (a `CompositeStore`).
    static let googleStates: Set<String> = ["v4-settings-accounts", "sync-behind"]

    static func apply(_ state: String, _ m: AppModel) -> Bool {
        switch state {
        case "v4-contacts":
            m.services.settingsPage = .contacts
            m.overlay = .settings
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "v4-settings-accounts":
            // a demo-connected Google account (fake server): it lists its calendars, and macOS Calendar's copy of it is hidden
            m.connectDemoGoogle()
            m.services.settingsPage = .accounts
            m.overlay = .settings
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "sync-behind":
            // a second account whose requests all fail
            m.connectDemoGoogle()
            let g = GoogleStore(email: "sam@northwind.example", api: GoogleCalendarAPI(http: FakeHTTPClient { _ in (Data(), 403) }, token: { "demo" }),
                                zone: m.math.timeZone, cacheURL: nil)
            m.services.google.composite?.add(g)
            g.sync()
            let until = Date().addingTimeInterval(5)
            while !m.services.google.isIdle && Date() < until { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
            m.storeChanged()
            m.openCalendars()
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "settings-shortcuts":
            m.services.settingsPage = .shortcuts
            m.overlay = .settings
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        default: return false
        }
        return true
    }
}
