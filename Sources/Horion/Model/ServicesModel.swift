import Foundation
import AppKit
import HorionKit

/// The SERVICES area's model functions (v4 Phase 8): Contacts access, names for bare addresses, the people the guest field suggests.
extension AppModel {
    func requestAccess() { Task { await store.requestAccess(); storeChanged() } }
    func openPrivacySettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(u) }
    }

    /// "N without a name · Allow Contacts", the guest menu's foot and Settings → Contacts: macOS asks once; after a "Don't Allow"
    /// only System Settings can change it.
    func allowContacts() {
        let c = services.contacts
        c.refreshAccess()
        switch c.access {
        case .allowed:
            showToast("Contacts already allowed")
        case .denied:
            if options.isHeadless || options.demo { showToast("Opens System Settings, Privacy & Security, Contacts"); return }
            if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Contacts") { NSWorkspace.shared.open(u) }
        case .notDetermined:
            c.requestAccess { [weak self] ok in
                guard let self else { return }
                self.showToast(ok ? "Contacts allowed. Names now come from Contacts." : "Contacts not allowed. Addresses stay bare.")
                if self.panelMenus.open == .guests { self.focusEditorField(.guest) }
            }
        }
    }

    /// A guest as the editor shows it: a missing name filled from Apple Contacts, then Google contacts.
    func displayed(_ a: Attendee) -> Attendee { services.resolved(a) }
    func displayed(_ list: [Attendee]) -> [Attendee] { services.resolved(list) }

    /// The people of the loaded events (the demo has its own list).
    var recentPeople: [Teammate] { store.isDemo ? store.teammates : index.people }

    /// Everyone the guest field can suggest, without duplicates: the store's people (recent guests), Apple Contacts (once allowed),
    /// then Google contacts. The first entry for an address wins.
    func peopleDirectory() -> [Teammate] {
        var seen = Set<String>()
        var out: [Teammate] = []
        for t in recentPeople + services.contacts.people() + services.googlePeople where seen.insert(t.email.lowercased()).inserted { out.append(t) }
        return out
    }

    /// Where a suggestion comes from, for its icon: recent (the store), Contacts or Google.
    func peopleSource(_ t: Teammate) -> PeopleSource {
        let mail = t.email.lowercased()
        if recentPeople.contains(where: { $0.email.lowercased() == mail }) { return .recent }
        if services.contacts.people().contains(where: { $0.email.lowercased() == mail }) { return .contacts }
        return .google
    }
}

extension AppModel {
    /// Called once from `init`: Google accounts join the app's `CompositeStore`, their errors become toasts, and the real app polls.
    func wireServices() {
        let g = services.google
        g.onError = { [weak self] m in
            // the sign-in card says it already
            if let self, self.onboarding != .signIn || self.services.google.connectProblem != m { self.showToast(m) }
        }
        g.onInsertFailed = { [weak self] e, temp in self?.restoreDraft(e, was: temp) }
        if let ek = ((store as? CompositeStore)?.base ?? store) as? EventKitStore {
            ek.onError = { [weak self] m in self?.showToast(m) }
            ek.onNoUndo = { [weak self] change in self?.cannotUndo(change) }
        }
        g.onPeople = { [weak self] p in self?.services.setGooglePeople(p) }
        // demo runs (fake Google server): every write shows the request it made, as a debug line
        if options.demo { g.onRequest = { [weak self] line in self?.showToast(line) } }
        guard let c = store as? CompositeStore else { return }
        decideMacCalendars()
        g.attach(c, zone: math.timeZone, restore: !options.demo)
        guard !options.demo && !options.isHeadless else { return }
        g.startPolling()
        g.onRevokeFailed = { Self.revokeFailedAlert($0) }
    }

    /// Remove could not make Google end the account's access: the user can end it on Google's page for third-party access.
    static func revokeFailedAlert(_ email: String) {
        let a = NSAlert()
        a.messageText = "Google may still give Horion access to \(email)"
        a.informativeText = "Google did not confirm that the access ended. You can end it in your Google Account."
        a.addButton(withTitle: "Open Google Account")   // the first button is the rightmost one
        a.addButton(withTitle: "Not now")
        NSApp.activate(ignoringOtherApps: true)   // the answer can come after Horion left the front
        if a.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(googleAccessPage) }
    }
    static let googleAccessPage = URL(string: "https://myaccount.google.com/connections")!

    /// Settings → Calendars → "Connect Google account". Without a client ID it only explains what is missing.
    func connectGoogle() {
        services.google.connect()
    }

    func disconnectGoogle(_ email: String) {
        services.google.disconnect(email)
        storeChanged()
        showToast("Removed \(email)")
    }

    /// macOS Calendar accounts hidden because a connected Google account syncs them directly.
    var hiddenDuplicateAccounts: [String] { (store as? CompositeStore)?.hiddenBaseAccounts.map(\.name) ?? [] }

    /// Tests and snapshots: connects the demo Google account (fake server) and waits until its first sync is in.
    @discardableResult
    func connectDemoGoogle(http: FakeHTTPClient? = nil) -> GoogleStore? {
        guard store is CompositeStore else { return nil }
        let s = services.google.connectDemo(http: http)
        let until = Date().addingTimeInterval(5)
        while !services.google.isIdle && Date() < until { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        storeChanged()
        return s
    }
}

enum PeopleSource { case recent, contacts, google }
