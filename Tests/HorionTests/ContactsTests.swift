import Testing
import Foundation
import HorionKit
@testable import Horion

/// v4 Phase 8a: Allow Contacts, names for bare addresses in the editor, guest suggestions from Contacts. Fakes only: no `CNContactStore`.
@MainActor
@Suite("Contacts")
struct ContactsTests {
    func model(access: ContactsAccess = .notDetermined, grants: Bool = true) -> (AppModel, FakeContacts) {
        let o = LaunchOptions.parse(["Horion", "--fixture", "v4", "--freeze-clock"])
        let fake = FakeContacts(["dion.k@example.com": "Dion Kraft", "sam@example.net": "Sam Rivera", "kim.lindqvist@example.org": "Kim Lindqvist"],
                                access: access, grants: grants)
        return (AppModel(store: DemoStore(), options: o, persist: false, services: Services(contacts: fake)), fake)
    }

    @Test func lookupsAreCached() {
        let (m, fake) = model(access: .allowed)
        let a = Attendee(email: "dion.k@example.com")
        for _ in 0..<5 { _ = m.displayed(a) }
        #expect(fake.lookups == 1)
    }

    @Test func deniedKeepsAddressesBareAndPointsToSystemSettings() {
        let (m, fake) = model(grants: false)
        m.allowContacts()
        #expect(m.services.contacts.access == .denied)
        #expect(m.displayed(m.event(id: "v4.wg")!.attendees).filter { $0.name == nil && !$0.isMe }.count == 2)
        m.allowContacts()
        #expect(fake.requests == 1)     // macOS asks once
        #expect(m.toast?.text.contains("System Settings") == true)
    }

    @Test func guestSuggestionsAddContactsOnceAllowed() {
        let (m, _) = model()
        m.select(eventID: "v4.d4")
        #expect(!m.guestSuggestions("Kim").contains { $0.email == "kim.lindqvist@example.org" })
        m.allowContacts()
        let s = m.guestSuggestions("Kim")
        #expect(s.first?.email == "kim.lindqvist@example.org")
        #expect(m.peopleSource(s[0]) == .contacts)
        // the store's people stay first and are not repeated
        let all = m.peopleDirectory()
        #expect(Set(all.map { $0.email.lowercased() }).count == all.count)
    }
}
