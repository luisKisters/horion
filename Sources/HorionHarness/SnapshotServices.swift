import AppKit
import HorionKit
@testable import Horion

/// Snapshot states of the SERVICES area (v4 Phase 8) on the v4 fixture: Settings → Contacts and Settings → Accounts.
@MainActor
enum SnapshotServices {
    static let states = ["v4-contacts", "v4-settings-accounts", "settings-shortcuts", "invitations", "signed-out", "sync-behind", "duplicate"] + onboarding
    static let onboarding = ["onboarding", "onboarding-found", "onboarding-waiting", "onboarding-problem", "onboarding-ready"]
    /// States that need the demo Google account (a `CompositeStore`).
    static let googleStates: Set<String> = Set(["v4-settings-accounts", "invitations", "signed-out", "sync-behind"] + onboarding)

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
            if let e = m.store.searchCorpus(around: m.now).first(where: { $0.title == "Flat dinner" }) { m.duplicateEvent(e) }
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "onboarding": break
        case "onboarding-found": m.services.onboarding.found = ["sam.rivera@gmail.com", "sam@northwind.example"]; m.services.onboarding.index = 0
        // a sign-in runs in a main-actor Task, which never starts here: its result is set by hand
        case "onboarding-waiting": m.services.google.openURL = { _ in true }; m.onboardingSignIn()
        case "onboarding-problem": m.services.google.connectProblem = GoogleAuth.problem(GoogleAuth.AuthError.noBrowser)
        case "onboarding-ready": m.services.onboarding.welcomes = true; m.connectDemoGoogle()
        default: return false
        }
        return true
    }
}
