import AppKit
import HorionKit
@testable import Horion

/// Snapshot states of the SERVICES area (v4 Phase 8) on the v4 fixture: Settings → Contacts and Settings → Accounts.
@MainActor
enum SnapshotServices {
    static let states = ["v4-contacts", "v4-settings-accounts", "settings-shortcuts", "invitations", "signed-out", "sync-behind", "busy-times", "duplicate"] + onboarding
    static let onboarding = ["onboarding", "onboarding-found", "onboarding-waiting", "onboarding-problem", "onboarding-ready", "onboarding-refused", "onboarding-nothing-yet", "onboarding-no-access"]
    /// States that need the demo Google account (a `CompositeStore`).
    static let googleStates: Set<String> = Set(["v4-settings-accounts", "invitations", "signed-out", "sync-behind", "busy-times"] + onboarding)

    static func apply(_ state: String, _ m: AppModel) -> Bool {
        switch state {
        case "v4-contacts":
            m.services.settingsPage = .calendars
            m.overlay = .settings
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "v4-settings-accounts":
            // a demo-connected Google account (fake server): it lists its calendars, and macOS Calendar's copy of it is hidden
            m.connectDemoGoogle()
            m.services.settingsPage = .calendars
            m.overlay = .settings
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "sync-behind":
            // a second account whose requests all fail
            second(m) { _ in (Data(), 403) }
            m.openCalendars()
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "busy-times":
            // a second account with a colleague's calendar, shared as free and busy only
            let zone = m.math.timeZone
            let busy = [(1, 11, 12.5), (3, 14.25, 16), (4, 12.5, 14)].enumerated().map { i, b in
                let day = m.math.addDays(DemoDataV4.weekStart, b.0)
                let at = { (h: Double) in GDateTime(dateTime: RFC3339.string(m.math.date(on: day, minutes: Int(h * 60)), zone: zone)) }
                return GEvent(id: "b\(i)", status: "confirmed", start: at(b.1), end: at(b.2))
            }
            second(m) { r in
                let list = GCalendarList(items: [GCalendarListEntry(id: "pia@example.com", summary: "Pia Neumann", accessRole: "freeBusyReader", selected: true)])
                return ((try? r.path.hasSuffix("calendarList") ? JSONEncoder().encode(list) : JSONEncoder().encode(GEventsPage(items: busy, nextSyncToken: "t"))) ?? Data(), 200)
            }
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "settings-shortcuts":
            m.services.settingsPage = .shortcuts
            m.overlay = .settings
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "invitations": m.connectDemoGoogle(); m.setNow(DemoDataV4.weekStart.addingTimeInterval(34 * 3600))   // Tuesday 10:00: two are open
        case "signed-out":
            let server = DemoGoogleServer()
            let http = FakeHTTPClient { server.handle($0) }
            let s = m.connectDemoGoogle(http: http)
            http.handler = { $0.url == GoogleOAuth.tokenEndpoint ? (Data(#"{"error":"invalid_grant"}"#.utf8), 400) : (Data(), 401) }
            s?.sync()
            let until = Date().addingTimeInterval(4)
            while Date() < until, s?.needsReconnect == false { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        case "duplicate":
            if let e = m.index.searchable(around: m.now).first(where: { $0.title == "Flat dinner" }) { m.duplicateEvent(e) }
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "onboarding": break
        case "onboarding-found": m.services.onboarding.found = ["sam.rivera@gmail.com", "sam@northwind.example"]; m.services.onboarding.index = 0
        // a sign-in runs in a main-actor Task, which never starts here: its result is set by hand
        case "onboarding-waiting": m.services.google.openURL = { _ in true }; m.onboardingSignIn()
        case "onboarding-problem": m.services.google.connectProblem = GoogleAuth.problem(GoogleAuth.AuthError.noBrowser)
        case "onboarding-ready": m.services.onboarding.welcomes = true; m.connectDemoGoogle()
        // signed in, but the account's organization blocks its calendars
        case "onboarding-refused": m.services.onboarding.welcomes = true; m.connectDemoGoogle(http: FakeHTTPClient { _ in (Data(), 403) })
        case "onboarding-nothing-yet": m.connectDemoGoogle(http: FakeHTTPClient { _ in (Data(), 503) })
        case "onboarding-no-access": (m.composite?.base as? DemoStore)?.authorization = .denied; m.settings.macCalendars = true; m.composite?.showsBase = true; m.storeChanged()
        default: return false
        }
        return true
    }

    /// The demo Google account and beside it one more, synced against `answer`.
    private static func second(_ m: AppModel, answer: @escaping @Sendable (FakeHTTPClient.Sent) -> (Data, Int)) {
        m.connectDemoGoogle()
        let g = GoogleStore(email: "sam@northwind.example", api: GoogleCalendarAPI(http: FakeHTTPClient(handler: answer), token: { "demo" }), zone: m.math.timeZone, cacheURL: nil)
        m.services.google.composite?.add(g)
        g.sync()
        let until = Date().addingTimeInterval(5)
        while !m.services.google.isIdle && Date() < until { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        m.storeChanged()
    }
}
