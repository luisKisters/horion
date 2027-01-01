import Testing
import Foundation
import HorionKit
@testable import Horion

/// HORION-80: a new invitation notifies once, and nothing old ever does. A fake server only.
@MainActor
@Suite("New invitations")
struct NewInvitationTests {
    /// One account with one calendar. `all`: what Google has. `changed`: what the next round with a token brings.
    final class Server: @unchecked Sendable {
        /// The main calendar, named after the address as at Google.
        let mail: String
        init(_ mail: String = "me@x.example") { self.mail = mail }
        let all = Held<[GEvent]>([]), changed = Held<[GEvent]>([]), expired = Held(false)
        /// What the next round brings into Ben's calendar, which he shares with me: "self" is Ben there.
        let ben = Held<[GEvent]>([]), role = Held("writer")
        lazy var client = FakeHTTPClient { [mail, all, changed, expired, ben, role] r in
            func json<T: Encodable>(_ v: T) -> (Data, Int) { ((try? JSONEncoder().encode(v)) ?? Data(), 200) }
            if r.path.hasSuffix("/calendarList") { return json(GCalendarList(items: [GCalendarListEntry(id: mail, summary: mail, accessRole: "owner", primary: true),
                                                                                                      GCalendarListEntry(id: "ben", summary: "Ben", accessRole: role.value, selected: true)])) }
            if r.path.contains("/calendars/ben/") { defer { ben.value = [] }; return json(GEventsPage(items: ben.value, nextSyncToken: "t")) }
            guard r.method == "GET", r.query["syncToken"] != nil else { return json(GEventsPage(items: all.value, nextSyncToken: "t")) }
            if expired.value { expired.value = false; return (Data(), 410) }
            defer { changed.value = [] }
            return json(GEventsPage(items: changed.value, nextSyncToken: "t"))
        }
        func bring(_ e: GEvent) { all.value.append(e); changed.value.append(e) }
    }

    static let now = DemoDataV4.now
    func invitation(_ id: String, days: Double = 1, reply: String = "needsAction", series: String? = nil, uid: String? = nil) -> GEvent {
        let f = { RFC3339.string($0, zone: DemoDataV4.math.timeZone) }, start = Self.now.addingTimeInterval(days * 86400)
        var g = GEvent(id: id, status: "confirmed", summary: id, start: GDateTime(dateTime: f(start)), end: GDateTime(dateTime: f(start.addingTimeInterval(3600))),
                       attendees: [GAttendee(email: "lea@x.example", organizer: true, responseStatus: "accepted"), GAttendee(email: "me@x.example", isSelf: true, responseStatus: reply)],
                       organizer: GPerson(email: "lea@x.example"), recurringEventId: series)
        g.iCalUID = uid ?? "\(series ?? id)@google.com"
        return g
    }

    func make(_ server: Server, base: CalendarStore? = nil) async -> (AppModel, GoogleStore) {
        let s = GoogleStore(email: "me@x.example", api: GoogleCalendarAPI(http: server.client, token: { "t" }), zone: DemoDataV4.math.timeZone)
        s.deliver = GoogleStore.taskDeliver
        let m = AppModel(store: CompositeStore(base: base ?? DemoStore(), google: [s]), options: LaunchOptions.parse(["Horion", "--fixture", "v4", "--freeze-clock"]), persist: false)
        m.settings.remindsOf = .nothing
        await round(m, s)
        return (m, s)
    }
    func round(_ m: AppModel, _ s: GoogleStore) async { s.sync(); await s.idle(); m.refreshUpcoming() }
    func shown(_ m: AppModel) -> [String] { m.meetingAlerts.filter(\.isInvitation).map(\.event.title) }

    @Test func aNewOneShowsOnceForTenMinutes() async throws {
        let server = Server()
        server.all.value = [invitation("old"), invitation("old far", days: 200)]
        let (m, s) = await make(server)
        #expect(shown(m).isEmpty, "the first sync: nothing is new")
        server.bring(invitation("new")); server.bring(invitation("new far", days: 200))
        await round(m, s)
        #expect(shown(m) == ["new", "new far"])
        await round(m, s)
        #expect(shown(m) == ["new", "new far"], "a round without news changes nothing")
        m.setNow(Self.now.addingTimeInterval(601))
        #expect(shown(m).isEmpty)
        // changed by the organizer, and the old far one comes into the next 60 days
        server.changed.value = [invitation("new", days: 2)]
        await round(m, s)
        m.setNow(Self.now.addingTimeInterval(150 * 86400))
        await round(m, s)
        #expect(shown(m).isEmpty, "already shown, or here from the start")
    }

    /// On Ben's calendar "me" is Ben: I do not answer for him, and a copy in my calendar does not say he comes.
    @Test(arguments: ["writer", "reader"]) func aSharedCalendarIsNotMe(role: String) async throws {
        let server = Server(); server.role.value = role
        var g = invitation("Planning")
        g.attendees = [GAttendee(email: "lea@x.example", organizer: true, responseStatus: "accepted"), GAttendee(email: "ben@x.example", isSelf: true, responseStatus: "accepted"), GAttendee(email: "me@x.example")]
        server.ben.value = [g]
        server.all.value = [invitation("Mine")]
        let (m, s) = await make(server)
        m.settings.defaultCalendarID = s.defaultCalendarID
        m.storeChanged()
        let e = try #require(s.searchCorpus(around: Self.now).first { $0.title == "Planning" }), mine = try #require(s.searchCorpus(around: Self.now).first { $0.title == "Mine" })
        #expect(!m.canRespond(e) && !m.setReply(.declined, eventID: e.id, far: e) && m.canRespond(mine))
        // my second account's address, or a calendar of mine that was invited itself
        for (address, answers) in [("ME@x.example", true), ("abc@group.calendar.google.com", true), ("ben@x.example", false)] {
            var x = e
            for i in x.attendees.indices where x.attendees[i].isMe { x.attendees[i].email = address }
            #expect(m.canRespond(x) == answers)
        }
        guard role == "reader" else { return }
        let guests = try #require(m.copyParts(of: e, at: e.start)?.guests)
        #expect(guests.map(\.email) == ["me@x.example", "lea@x.example", "ben@x.example"] && guests.map(\.isMe) == [true, false, false])
        #expect(guests[2].status == .needsAction)
    }

    @Test func aFullReadHasNoNews() async {
        let server = Server()
        let (m, s) = await make(server)
        server.all.value = [invitation("while the token was gone")]
        server.expired.value = true
        await round(m, s)
        #expect(m.openInvitations.count == 1 && shown(m).isEmpty)
    }

    @Test func moreOccurrencesAndCopiesAreNotNew() async {
        let server = Server()
        server.all.value = [invitation("weekly_1", series: "weekly", uid: "w@google.com"), invitation("copy", uid: "same@google.com")]
        let (m, s) = await make(server)
        server.bring(invitation("weekly_2", days: 8, series: "weekly", uid: "w@google.com"))
        server.bring(invitation("moved here", uid: "same@google.com"))
        await round(m, s)
        #expect(shown(m).isEmpty)
        // "this and following" moved by the organizer; Ben is invited to what I have already
        server.bring(invitation("later", days: 15, series: "weekly_R20261019T150000", uid: "w_R20261019T150000@google.com"))
        server.ben.value = [invitation("ben's copy", uid: "same@google.com")]
        await round(m, s)
        #expect(shown(m).isEmpty)
        // a new series is one invitation
        server.bring(invitation("run_1", series: "run")); server.bring(invitation("run_2", days: 8, series: "run"))
        await round(m, s)
        #expect(shown(m) == ["run_1"])
    }

    @Test func whatNeedsNoAnswerSaysNothing() async {
        let server = Server()
        let (m, s) = await make(server)
        server.bring(invitation("over", days: -1)); server.bring(invitation("accepted", reply: "accepted"))
        await round(m, s)
        #expect(shown(m).isEmpty)
        server.bring(invitation("a")); server.bring(invitation("b"))
        await round(m, s)
        #expect(shown(m) == ["a", "b"])
        server.changed.value = [invitation("a", reply: "accepted")]
        await round(m, s)
        #expect(shown(m) == ["b"], "answered elsewhere")
        m.meetingAlerts.first.map(m.closeMeetingAlert)
        await round(m, s)
        #expect(shown(m).isEmpty, "closed")
    }

    @Test func yesIsSentAndTakesItAway() async throws {
        let server = Server()
        let (m, s) = await make(server)
        server.bring(invitation("new"))
        await round(m, s)
        m.answerInvitation(try #require(m.meetingAlerts.first).event, .confirmed)
        #expect(shown(m).isEmpty)
        await s.idle(); m.refreshUpcoming()
        // Google may refuse the answer: the column asks again, the notification does not
        server.changed.value = [invitation("new")]
        await round(m, s)
        #expect(shown(m).isEmpty)
        #expect(server.client.sent.filter { $0.method == "PATCH" }.count == 1)
    }

    @Test func turnedOffForgetsAndMacOSGoesFirst() async throws {
        let server = Server(), mac = CountingStore()
        let (m, s) = await make(server, base: mac)
        m.settings.showsInvitations = false
        server.bring(invitation("while off"))
        await round(m, s)
        m.settings.showsInvitations = true
        #expect(shown(m).isEmpty, "turning it on shows no old ones")
        var copy = CalendarEvent(calendarID: try #require(mac.defaultCalendarID), title: "on this Mac", start: Self.now.addingTimeInterval(86400), end: Self.now.addingTimeInterval(90000))
        copy.externalID = "mac@google.com"
        copy.attendees = [Attendee(email: "me@x.example", isMe: true, status: .needsAction)]
        _ = try mac.create(copy)
        server.bring(invitation("on this Mac", uid: "mac@google.com")); server.bring(invitation("only Google"))
        await round(m, s)
        #expect(shown(m) == ["only Google"])
    }

    @Test func whileAwayItWaitsForTheReturn() async {
        let server = Server()
        let (m, s) = await make(server)
        m.screenWentOff(at: Self.now.addingTimeInterval(-60))
        server.bring(invitation("new"))
        await round(m, s)
        #expect(shown(m).isEmpty)
        m.screenCameOn(at: Self.now.addingTimeInterval(3600))
        m.setNow(Self.now.addingTimeInterval(3600))
        #expect(shown(m) == ["new"])
        m.setNow(Self.now.addingTimeInterval(4200))
        #expect(shown(m).isEmpty)
    }

    /// Both of my addresses are invited, one yesterday: the new copy is asked, and no other one after a close.
    @Test func ofTwoAccountsTheNewCopyIsAsked() async throws {
        let first = Server(), second = Server("b@x.example")
        first.all.value = [invitation("mine since yesterday", uid: "both@google.com")]
        let (m, s) = await make(first)
        let b = GoogleStore(email: "b@x.example", api: GoogleCalendarAPI(http: second.client, token: { "t" }), zone: DemoDataV4.math.timeZone)
        b.deliver = GoogleStore.taskDeliver
        m.composite?.add(b)
        await round(m, b)
        second.bring(invitation("new for b", uid: "both@google.com")); second.bring(invitation("later in a", uid: "late@google.com"))
        await round(m, b)
        #expect(shown(m).sorted() == ["later in a", "new for b"] && m.meetingAlerts.allSatisfy { $0.event.id.hasPrefix("google:b@") })
        m.meetingAlerts.forEach(m.closeMeetingAlert)
        first.bring(invitation("later in a", uid: "late@google.com"))
        await round(m, s)
        #expect(shown(m).isEmpty)
    }
}
