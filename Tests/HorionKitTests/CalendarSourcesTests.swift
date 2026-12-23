import Testing
import Foundation
@testable import HorionKit

@Suite("Calendar sources")
struct CalendarSourcesTests {
    func account(_ name: String, _ calendars: [String], writable: Bool = true) -> CalendarAccount {
        CalendarAccount(id: name, name: name, calendars: calendars.map { CalendarInfo(id: "\(name)/\($0)", accountID: name, title: $0, colorHex: "#000000", isWritable: writable) })
    }

    /// macOS calls a Google account "Google" when the user does not rename it: it is still the same account.
    @Test func theMacsCopyOfAGoogleAccountIsFound() {
        let titles: Set = ["sam@example.com", "Family", "Holidays"]
        #expect(CalendarSources.isCopy(account("Google", ["sam@example.com", "Family"]), ofGoogle: "sam@example.com", titles: titles))
        #expect(CalendarSources.isCopy(account("Sam@example.com", ["Work"]), ofGoogle: "sam@example.com", titles: titles))
        // iCloud has a "Family" too, and another Google account may have Sam's calendar shared to it: both stay
        #expect(!CalendarSources.isCopy(account("iCloud", ["Family"]), ofGoogle: "sam@example.com", titles: titles))
        #expect(!CalendarSources.isCopy(account("Google", ["kim@example.com", "sam@example.com"]), ofGoogle: "sam@example.com", titles: titles))
    }

    @Test func aChangedOccurrenceHasItsSeriesID() {
        #expect(CalendarSources.sharedID("abc@google.com/RID=499384800") == "abc@google.com")
        #expect(CalendarSources.sharedID("abc@google.com") == "abc@google.com" && CalendarSources.sharedID(nil) == nil)
    }

    @Test func googleAccountsOfThisMac() {
        let list = [account("iCloud", ["Home", "sam@icloud.com"]), account("Google", ["sam@example.com", "Family"]), account("kim@gmail.com", ["Kim"]),
                    account("kim@fastmail.com", ["Personal"]), account("work@corp.example", ["work@corp.example"]), account("Gmail", ["sam@example.com"])]
        #expect(CalendarSources.googleAddresses(list) == ["sam@example.com", "kim@gmail.com", "work@corp.example"])
        // a calendar someone shared read-only is not this person's address
        #expect(CalendarSources.googleAddresses([account("Google", ["boss@example.com"], writable: false)]).isEmpty)
    }

    @Test func openInvitationsAreTheOnesToAnswer() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        func e(_ id: String, _ hours: Double, _ s: ResponseStatus = .needsAction, series: String? = nil, mine: Bool = false) -> CalendarEvent {
            CalendarEvent(id: id, seriesID: series, calendarID: "c", title: id, start: now.addingTimeInterval(hours * 3600), end: now.addingTimeInterval((hours + 1) * 3600), status: s,
                          attendees: [Attendee(email: "me@x.example", name: "Me", isOrganizer: mine, isMe: true, status: s), Attendee(email: "kim@x.example", name: "Kim", isOrganizer: !mine)])
        }
        let list = [e("s2", 48, series: "s"), e("s1", 24, series: "s"), e("over", -2), e("runs", -0.5), e("yes", 3, .confirmed), e("mine", 4, mine: true), e("one", 5)]
        #expect(Invitations.open(list, now: now).map(\.id) == ["runs", "one", "s1"])
    }

    @Test func aCalendarWithoutANameOrColour() {
        #expect(GCalendarListEntry(id: "x1@group.calendar.google.com", summary: " ").title == "Calendar without a name")
        #expect(GCalendarListEntry(id: "kim@example.com").title == "kim@example.com")
        #expect(GCalendarListEntry(id: "c", summary: "Work", summaryOverride: "").title == "Work")
        #expect(GCalendarListEntry(id: "c", backgroundColor: "").hex == "#5B8DEF" && GCalendarListEntry(id: "c", backgroundColor: "#16a765").hex == "#16a765")
    }

    @Test func aWorkingLocationIsNoEvent() {
        var g = GEvent(id: "w", status: "confirmed", summary: "Home", start: GDateTime(date: "2026-10-01"), end: GDateTime(date: "2026-10-02"))
        #expect(GoogleMapping.event(g, id: "w", calendarID: "c", zone: .current) != nil)
        g.eventType = "workingLocation"
        #expect(GoogleMapping.event(g, id: "w", calendarID: "c", zone: .current) == nil)
    }
}
