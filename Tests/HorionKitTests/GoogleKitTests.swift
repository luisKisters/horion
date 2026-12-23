import Testing
import Foundation
import HorionKit

/// The JSON fixtures in Fixtures/google (shapes of the Google Calendar and People APIs, invented data).
func googleFixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/google"))
    return try Data(contentsOf: url)
}
func googleFixture<T: Decodable>(_ name: String, as: T.Type) throws -> T { try JSONDecoder().decode(T.self, from: googleFixture(name)) }

/// v4 Phase 8b: Google JSON to events, PKCE, OAuth URLs, the sync-token state machine.
@Suite("Google mapping")
struct GoogleMappingTests {
    let berlin = TimeZone(identifier: "Europe/Berlin")!

    func events() throws -> [GEvent] {
        try googleFixture("events-page1", as: GEventsPage.self).items! + googleFixture("events-page2", as: GEventsPage.self).items!
    }
    func map(_ g: GEvent, defaults: [Int] = [10]) -> CalendarEvent? {
        GoogleMapping.event(g, id: "g:" + (g.id ?? ""), calendarID: "cal", defaultReminders: defaults, zone: berlin)
    }

    /// The fast reader gives what Foundation's gives, and leaves the rest to it.
    @Test func datesAreReadAsFoundationReadsThem() {
        let f = ISO8601DateFormatter()
        for day in stride(from: -40_000, to: 60_000, by: 13) {
            let d = Date(timeIntervalSince1970: Double(day) * 86400 + Double(abs(day) * 7919 % 86400))
            for zone in ["GMT", "Europe/Berlin", "Asia/Kolkata", "America/St_Johns"] {
                f.timeZone = TimeZone(identifier: zone)!
                let s = f.string(from: d)
                // before about 1935 some zones were off by seconds: not in this form
                #expect(RFC3339.plain(s) == d || day < -12_000 && zone != "GMT" && RFC3339.plain(s) == nil, "\(s)")
            }
        }
        for s in ["2024-02-29T00:00:00Z", "2000-02-29T23:59:59-11:30"] { #expect(RFC3339.plain(s) == f.date(from: s) && RFC3339.plain(s) != nil) }
        for s in ["2026-02-29T00:00:00Z", "2026-10-04", "2026-10-04T15:10:00.123Z", "2026-1a-04T15:10:00Z", "", "2026-10-04T15:10:00+0200"] { #expect(RFC3339.plain(s) == nil, "\(s)") }
        #expect(RFC3339.date("2026-10-04T15:10:00.500Z") == Date(timeIntervalSince1970: 1_791_126_600.5))
    }

    @Test func attendeesSelfOrganizerAndStatuses() throws {
        let e = try #require(map(events()[0]))
        #expect(e.title == "Flat dinner" && e.location == "Kitchen, 12 Harbour Street" && e.notes == "Everyone brings something to eat.")
        // the room is a resource, not a guest
        #expect(e.attendees.count == 5)
        let me = try #require(e.attendees.first { $0.isMe })
        #expect(me.email == "sam.rivera@example.com" && me.isOrganizer && e.iAmOrganizer && e.status == .confirmed)
        #expect(e.attendees.map(\.status) == [.confirmed, .confirmed, .tentative, .declined, .needsAction])
        #expect(e.attendees[3].name == nil && e.attendees[4].isOptional)
        #expect(e.seriesID == "flatdinner" && e.isRecurring)
    }

    @Test func invitationIsUnansweredAndUsesDefaultReminders() throws {
        let e = try #require(map(events()[1], defaults: [10, 30]))
        #expect(e.status == .needsAction && e.isUnaccepted && !e.iAmOrganizer && e.organizer?.email == "jonas.weber@example.org")
        #expect(e.reminders == [10, 30])
        // "Z" and fractional seconds are both RFC 3339
        #expect(e.start == RFC3339.date("2026-10-01T17:00:00+02:00") && e.durationMinutes == 60)
    }

    @Test func conferenceDataRemindersAndColor() throws {
        let e = try #require(map(events()[0]))
        #expect(e.conferencing == "https://meet.google.com/cmv-hjhb-qgb" && CallLink.parse(e)?.kind == .meet)
        #expect(e.reminders == [10, 30], "the email reminder one day before is not a reminder that notifies")
        #expect(e.colorHex == EventColors.google.first { $0.name == "Sage" }?.hex)
        #expect(e.timeZoneID == "Europe/Berlin")
        #expect(e.start == RFC3339.date("2026-10-04T17:00:00Z"))
    }

    @Test func allDayDatesAreMidnightAndExclusive() throws {
        let e = try #require(map(events()[2]))
        var cal = Calendar(identifier: .gregorian); cal.timeZone = berlin
        #expect(e.isAllDay && e.start == cal.date(from: DateComponents(year: 2026, month: 10, day: 2)))
        #expect(e.end == cal.date(from: DateComponents(year: 2026, month: 10, day: 5)))
        #expect(e.availability == .free && e.visibility == .private && e.colorHex == "#D9443A")
    }

    @Test func recurrenceRuleAndCancelled() throws {
        let e = try #require(map(events()[3]))
        #expect(e.recurrence?.frequency == .weekly && e.recurrence?.weekdays == [1] && e.recurrence?.until != nil)
        #expect(e.seriesID == "run")
        #expect(map(GEvent(id: "x", status: "cancelled")) == nil)
        let r = try #require(e.recurrence)
        #expect(RRule.parse(RRule.format(r, zone: berlin)) == r)
    }

    @Test func colorIDsRoundTrip() {
        for id in (1...11).map(String.init) {
            let hex = GoogleColors.hex(colorId: id)
            #expect(hex != nil && GoogleColors.colorId(hex: hex!) == id)
        }
        #expect(Set((1...11).compactMap { GoogleColors.hex(colorId: String($0)) }).count == 11)
    }

    @Test func writeBodyRoundTrips() throws {
        let e = try #require(map(events()[0]))
        let body = GoogleMapping.body(e, zone: berlin, meetRequestID: "req-1")
        #expect(body.start?.dateTime == "2026-10-04T19:00:00+02:00" && body.start?.timeZone == "Europe/Berlin")
        #expect(body.conferenceData?.createRequest == GCreateRequest(requestId: "req-1", conferenceSolutionKey: GSolutionKey(type: "hangoutsMeet")))
        #expect(body.colorId == "2" && body.reminders?.useDefault == false && body.reminders?.overrides?.map(\.minutes) == [10, 30])
        let back = try #require(GoogleMapping.event(body, id: e.id, calendarID: "cal", zone: berlin))
        #expect(back.start == e.start && back.end == e.end && back.title == e.title && back.attendees.map(\.email) == e.attendees.map(\.email))
        let allDay = try #require(map(events()[2]))
        let b2 = GoogleMapping.body(allDay, zone: berlin)
        #expect(b2.start?.date == "2026-10-02" && b2.end?.date == "2026-10-05" && b2.start?.dateTime == nil)
    }

    @Test func patchHasOnlyTheChangedFields() throws {
        let e = try #require(map(events()[0]))
        var n = e
        n.title = "Flat dinner and games"
        let p = try #require(GoogleMapping.patch(old: e, new: n, zone: berlin))
        let json = String(decoding: try JSONEncoder().encode(p), as: UTF8.self)
        #expect(json == #"{"summary":"Flat dinner and games"}"#)
        #expect(GoogleMapping.patch(old: e, new: e, zone: berlin) == nil)
        n = e; n.addGuest("kim.lindqvist@example.org")
        let g = try #require(GoogleMapping.patch(old: e, new: n, zone: berlin))
        #expect(g.attendees?.count == 6 && g.summary == nil)
    }

    /// HORION-45: only popup reminders notify; a save that changes the reminders keeps the email ones.
    @Test func emailRemindersDoNotNotifyAndStayOnSave() throws {
        let g = try events()[0]
        let e = try #require(map(g))
        let start = e.start
        #expect(MeetingAlerts.fireTimes(e, leadMinute: false) == [30, 10].map { start.addingTimeInterval(-Double($0) * 60) })
        let kept = GoogleMapping.keptReminders(g.reminders, defaults: [])
        #expect(kept == [GReminder(method: "email", minutes: 1440)])
        var n = e
        n.reminders = [10]
        let p = try #require(GoogleMapping.patch(old: e, new: n, zone: berlin, kept: kept))
        #expect(p.reminders?.overrides == [GReminder(minutes: 10), GReminder(method: "email", minutes: 1440)])
        // the calendar's defaults (`useDefault`): popup ones are reminders, email ones are kept
        let defaults = [GReminder(minutes: 10), GReminder(method: "email", minutes: 60)]
        #expect(GoogleMapping.popupMinutes(defaults) == [10])
        #expect(GoogleMapping.keptReminders(GReminders(useDefault: true), defaults: defaults) == [GReminder(method: "email", minutes: 60)])
        var sync = GoogleCalendarSync()
        sync.apply(GEventsPage(nextSyncToken: "t", defaultReminders: defaults))
        #expect(sync.defaultReminders == [10])
    }

    @Test func replyIsAPatchOfMyEntryOnly() throws {
        let e = try #require(map(events()[1]))
        var n = e
        n.status = .confirmed
        #expect(GoogleMapping.onlyReplyChanged(old: e, new: n))
        let body = GoogleMapping.rsvp(selfEmail: "sam.rivera@example.com", status: .confirmed)
        let json = String(decoding: try JSONEncoder().encode(body), as: UTF8.self)
        #expect(json.contains(#""attendeesOmitted":true"#) && json.contains(#""responseStatus":"accepted""#))
        #expect(body.attendees?.count == 1 && body.summary == nil)
        n.title = "x"
        #expect(!GoogleMapping.onlyReplyChanged(old: e, new: n))
    }

    @Test func calendarListDecodes() throws {
        let l = try googleFixture("calendar-list", as: GCalendarList.self)
        #expect(l.items?.count == 3 && l.items?[0].primary == true && l.items?[2].accessRole == "reader")
    }

    // HORION-20: a rule Horion cannot hold all of keeps the calendar's text, and writes send that text back
    @Test func rulesHorionCannotHoldKeepTheirText() throws {
        let lines = ["RRULE:FREQ=MONTHLY;BYDAY=1MO;COUNT=10", "RRULE:FREQ=MONTHLY;BYDAY=-1FR", "RRULE:FREQ=MONTHLY;BYMONTHDAY=15",
                     "RRULE:FREQ=MONTHLY;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=-1", "RRULE:FREQ=WEEKLY;COUNT=10;BYDAY=TU",
                     "RRULE:FREQ=WEEKLY;WKST=SU;INTERVAL=2;BYDAY=SU,MO"]
        var e = try #require(map(events()[0]))
        for line in lines {
            let r = try #require(RRule.parse(line))
            e.recurrence = r
            #expect(!r.isHeld && GoogleMapping.body(e, zone: berlin).recurrence == [line], "\(line)")
        }
        for line in ["RRULE:FREQ=WEEKLY;BYDAY=MO,TH", "RRULE:FREQ=WEEKLY;WKST=SU;BYDAY=TU", "RRULE:FREQ=DAILY;INTERVAL=3;UNTIL=20270101T000000Z"] {
            #expect(RRule.parse(line)?.isHeld == true, "\(line)")
        }
        // a second rule makes the series one Horion cannot hold
        #expect(RRule.recurrence(["RRULE:FREQ=WEEKLY;BYDAY=MO", "RRULE:FREQ=WEEKLY;BYDAY=FR"])?.isHeld == false)
    }

    @Test func aNewRuleKeepsTheSkippedDates() throws {
        let skip = "EXDATE;TZID=Europe/Berlin:20261012T100000"
        let g = GEvent(id: "s", summary: "Standup", start: GDateTime(dateTime: "2026-10-05T10:00:00+02:00", timeZone: "Europe/Berlin"),
                       end: GDateTime(dateTime: "2026-10-05T10:15:00+02:00", timeZone: "Europe/Berlin"), recurrence: ["RRULE:FREQ=WEEKLY;BYDAY=MO", skip])
        let old = try #require(map(g))
        #expect(old.recurrence?.isHeld == true && old.recurrence == Recurrence(frequency: .weekly, weekdays: [2]), "equal to the menu's rule")
        var new = old
        new.recurrence = Recurrence(frequency: .weekly, interval: 2, weekdays: [2])
        #expect(GoogleMapping.patch(old: old, new: new, zone: berlin)?.recurrence == ["RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=MO", skip])
        // this and following ends the old series and keeps the rest of its rule
        #expect(RRule.ended(["RRULE:FREQ=MONTHLY;BYDAY=1MO;COUNT=10", skip], until: Date(timeIntervalSince1970: 1_800_000_000))
                == ["RRULE:FREQ=MONTHLY;BYDAY=1MO;UNTIL=20270115T080000Z", skip])
    }

    @Test func thisAndFollowingKeepsGuestSettingsAndTheCount() throws {
        let json = #"{"summary":"Board","guestsCanSeeOtherGuests":false,"guestsCanInviteOthers":false,"attachments":[{"fileUrl":"https://drive.google.com/x","title":"Agenda"}],"recurrence":["RRULE:FREQ=WEEKLY;BYDAY=MO;COUNT=10"]}"#
        let m = try JSONDecoder().decode(GEvent.self, from: Data(json.utf8))
        let t = GDateTime(dateTime: "2026-11-09T10:00:00+01:00", timeZone: "Europe/Berlin")
        let g = GoogleMapping.following(m, change: GEvent(summary: "Board (moved)"), start: t, end: t, past: 5)
        #expect(g.guestsCanSeeOtherGuests == false && g.guestsCanInviteOthers == false && g.attachments?.first?.title == "Agenda")
        #expect(g.summary == "Board (moved)" && g.recurrence == ["RRULE:FREQ=WEEKLY;BYDAY=MO;COUNT=5"], "the 6th of 10: 5 left, not 10 more")
    }

    // CodeRabbit on #71: COUNT as the first part, added and skipped dates, and the all-day day in the calendar's zone
    @Test func theCountOfASplitSeries() throws {
        #expect(RRule.hasCount(["RRULE:COUNT=10;FREQ=WEEKLY"]) && RRule.hasCount(["RRULE:FREQ=WEEKLY;COUNT=10"]) && !RRule.hasCount(["RRULE:FREQ=WEEKLY"]))
        let cut = RFC3339.date("2027-01-03T10:00:00Z")!
        // daily from 1 Jan 10:00 UTC: 1 and 2 Jan are the rule's places before 3 Jan
        // an added date: Google lists 1 Jan 10:00, 1 Jan 15:00 and 2 Jan
        #expect(RRule.positions(instances: 3, lines: ["RRULE:FREQ=DAILY;COUNT=5", "RDATE:20270101T150000Z"], before: cut, zone: berlin) == 2)
        // a skipped date (one before the cut, one after): Google lists only 1 Jan
        let skipped = ["RRULE:FREQ=DAILY;COUNT=5", "EXDATE;TZID=Europe/Berlin:20270102T110000,20270104T110000"]
        #expect(RRule.positions(instances: 1, lines: skipped, before: cut, zone: berlin) == 2)
        #expect(RRule.dates(["EXDATE;VALUE=DATE:20270102"], "EXDATE", zone: berlin) == [RFC3339.day("2027-01-02", zone: berlin)!])
        #expect(RRule.dates(["RDATE;VALUE=PERIOD:20270101T150000Z/PT1H"], "RDATE", zone: berlin) == [RFC3339.date("2027-01-01T15:00:00Z")!])
        // an all-day Monday read at UTC midnight splits at Berlin's midnight, so that day itself is not counted
        let utc = TimeZone(identifier: "UTC")!
        let day = CalendarEvent(calendarID: "c", title: "x", start: RFC3339.day("2026-11-16", zone: utc)!, end: RFC3339.day("2026-11-17", zone: utc)!, isAllDay: true)
        #expect(GoogleMapping.cutoff(day, appZone: utc, calendarZone: berlin) == RFC3339.date("2026-11-15T23:00:00Z")!)
    }

    @Test func aMovedInstanceCountsByItsPlaceInTheSeries() {
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        let cut = RFC3339.date("2027-01-03T10:00:00Z")!
        let t = { (s: String) in GDateTime(dateTime: s) }
        var movedLater = GEvent(start: t("2027-01-05T10:00:00Z"))   // 1 Jan, moved after the cut
        movedLater.originalStartTime = t("2027-01-01T10:00:00Z")
        var movedEarlier = GEvent(start: t("2026-12-30T10:00:00Z"))   // 4 Jan, moved before the cut
        movedEarlier.originalStartTime = t("2027-01-04T10:00:00Z")
        var second = GEvent(start: t("2027-01-02T10:00:00Z"))
        second.originalStartTime = t("2027-01-02T10:00:00Z")
        #expect(RRule.instances([movedLater, movedEarlier, second], before: cut, zone: berlin) == 2)
    }
}

@Suite("Google OAuth and PKCE")
struct GoogleOAuthTests {
    /// RFC 7636 Appendix B.
    @Test func pkceRFC7636Vector() {
        let bytes: [UInt8] = [116, 24, 223, 180, 151, 153, 224, 37, 79, 250, 96, 125, 216, 173, 187, 186, 22, 212, 37, 77, 105, 214, 191, 240, 91, 88, 5, 88, 83, 132, 141, 121]
        let v = PKCE.verifier(bytes: bytes)
        #expect(v == "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        #expect(PKCE.challenge(for: v) == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test func randomVerifierIsUnreservedAnd43Long() {
        let v = PKCE.verifier()
        #expect(v.count == 43 && v.allSatisfy { $0.isLetter || $0.isNumber || "-._~".contains($0) })
        #expect(PKCE.verifier() != v)
    }

    @Test func reversedClientIDAndRedirect() {
        let id = "1234-abcdef.apps.googleusercontent.com"
        #expect(GoogleOAuth.reversedClientID(id) == "com.googleusercontent.apps.1234-abcdef")
        #expect(GoogleOAuth.redirectURI(id) == "com.googleusercontent.apps.1234-abcdef:/oauth2redirect")
        #expect(GoogleOAuth.reversedClientID("not-a-client") == nil)
    }

    @Test func authorizationURLCarriesPKCEAndScopes() throws {
        let url = try #require(GoogleOAuth.authorizationURL(clientID: "1234-abc.apps.googleusercontent.com", challenge: "CH", state: "ST"))
        let q = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(url.host == "accounts.google.com")
        #expect(q["code_challenge"] == "CH" && q["code_challenge_method"] == "S256" && q["state"] == "ST" && q["response_type"] == "code")
        #expect(q["redirect_uri"] == "com.googleusercontent.apps.1234-abc:/oauth2redirect" && q["access_type"] == "offline")
        #expect(q["scope"]?.contains("https://www.googleapis.com/auth/calendar.events") == true && q["scope"]?.contains("contacts.other.readonly") == true)
        #expect(q["client_secret"] == nil)
    }

    @Test func codeNeedsTheSameState() {
        let u = URL(string: "com.googleusercontent.apps.1234-abc:/oauth2redirect?state=ST&code=4/xyz")!
        #expect(GoogleOAuth.code(from: u, state: "ST") == "4/xyz")
        #expect(GoogleOAuth.code(from: u, state: "other") == nil)
    }

    @Test func tokenBodies() {
        let b = String(decoding: GoogleOAuth.tokenRequestBody(code: "4/x y", verifier: "V", clientID: "1-a.apps.googleusercontent.com"), as: UTF8.self)
        #expect(b == "client_id=1-a.apps.googleusercontent.com&code=4%2Fx%20y&code_verifier=V&grant_type=authorization_code&redirect_uri=com.googleusercontent.apps.1-a%3A%2Foauth2redirect")
        let r = String(decoding: GoogleOAuth.refreshRequestBody(refreshToken: "R", clientID: "C"), as: UTF8.self)
        #expect(r == "client_id=C&grant_type=refresh_token&refresh_token=R")
    }

    @Test func idTokenEmail() {
        let payload = PKCE.base64url(Data(#"{"email":"sam.rivera@example.com","sub":"1"}"#.utf8))
        #expect(GoogleOAuth.email(fromIDToken: "h.\(payload).s") == "sam.rivera@example.com")
    }
}

@Suite("Google sync tokens")
struct GoogleSyncTests {
    @Test func fullSyncPagesThenIncremental() throws {
        var s = GoogleCalendarSync()
        let r1 = s.nextRequest()
        #expect(r1.isFull && r1.pageToken == nil)
        #expect(!s.apply(try googleFixture("events-page1", as: GEventsPage.self)))
        // a full sync is not visible until its last page
        #expect(s.items.isEmpty && s.isRunning)
        let r2 = s.nextRequest()
        #expect(r2 == .init(syncToken: nil, pageToken: "page-2"))
        #expect(s.apply(try googleFixture("events-page2", as: GEventsPage.self)))
        #expect(s.items.count == 4 && s.syncToken == "sync-1" && s.defaultReminders == [10] && !s.isRunning)
        let r3 = s.nextRequest()
        #expect(r3 == .init(syncToken: "sync-1", pageToken: nil) && !r3.isFull)
        #expect(s.apply(try googleFixture("events-incremental", as: GEventsPage.self)))
        #expect(s.items["trip"] == nil && s.items["run"]?.summary == "Sunday long run" && s.items.count == 3 && s.syncToken == "sync-2")
        #expect(s.fullSyncs == 1)
    }

    @Test func goneResetsTheStateAndSyncsInFull() throws {
        var s = GoogleCalendarSync()
        _ = s.nextRequest(); s.apply(try googleFixture("events-page1", as: GEventsPage.self))
        _ = s.nextRequest(); s.apply(try googleFixture("events-page2", as: GEventsPage.self))
        _ = s.nextRequest()
        s.restart()
        #expect(s.syncToken == nil && s.items.count == 4 && !s.isRunning, "what is kept stays until the full sync is done")
        let r = s.nextRequest()
        #expect(r.isFull && r.pageToken == nil && s.fullSyncs == 2)
    }

    @Test func stateSurvivesTheDiskCache() throws {
        var s = GoogleCalendarSync()
        _ = s.nextRequest(); s.apply(try googleFixture("events-page1", as: GEventsPage.self))
        _ = s.nextRequest(); s.apply(try googleFixture("events-page2", as: GEventsPage.self))
        let back = try JSONDecoder().decode(GoogleCalendarSync.self, from: JSONEncoder().encode(s))
        #expect(back == s && back.syncToken == "sync-1" && back.items.count == 4)
    }
}

@Suite("Google mapping review fixes")
struct GoogleMappingFixTests {
    let berlin = TimeZone(identifier: "Europe/Berlin")!
    func at(_ s: String) -> GDateTime { GDateTime(dateTime: s) }

    @Test func organizerFromTheOrganizerField() throws {
        // the guest list does not mark the organizer, and does not list them at all
        let g = GEvent(id: "x", summary: "Sync", start: at("2026-10-04T10:00:00Z"), end: at("2026-10-04T11:00:00Z"),
                       attendees: [GAttendee(email: "mara.hoffmann@example.com", responseStatus: "accepted")],
                       organizer: GPerson(email: "sam.rivera@example.com", displayName: "Sam Rivera", isSelf: true))
        let e = try #require(GoogleMapping.event(g, id: "x", calendarID: "c", zone: berlin))
        #expect(e.attendees.first?.email == "sam.rivera@example.com" && e.iAmOrganizer && e.attendees.count == 2 && e.myReply == .confirmed)
        // listed but not marked
        var h = g
        h.attendees = [GAttendee(email: "sam.rivera@example.com", isSelf: true, responseStatus: "accepted"), GAttendee(email: "mara.hoffmann@example.com")]
        let f = try #require(GoogleMapping.event(h, id: "x", calendarID: "c", zone: berlin))
        #expect(f.iAmOrganizer && f.attendees.count == 2)
    }

    @Test func iCalUIDBecomesTheExternalID() throws {
        var g = GEvent(id: "x", start: at("2026-10-04T10:00:00Z"), end: at("2026-10-04T11:00:00Z"))
        g.iCalUID = "abc@google.com"
        #expect(GoogleMapping.event(g, id: "x", calendarID: "c", zone: berlin)?.externalID == "abc@google.com")
    }

    @Test func resourcesGoBackWithAChangedGuestList() throws {
        let page = try googleFixture("events-page1", as: GEventsPage.self)
        let raw = try #require(page.items?.first)
        let e = try #require(GoogleMapping.event(raw, id: "x", calendarID: "c", zone: berlin))
        var n = e
        n.removeGuest(at: 0)
        let p = try #require(GoogleMapping.patch(old: e, new: n, zone: berlin, resources: raw.attendees ?? []))
        #expect(p.attendees?.contains { $0.resource == true && $0.email == "kitchen-room@resource.calendar.google.com" } == true)
        #expect(p.attendees?.filter { $0.resource != true }.count == 4)
    }

    @Test func plainLinksAreNotConferenceData() throws {
        let start = RFC3339.date("2026-10-04T10:00:00Z")!
        var e = CalendarEvent(calendarID: "c", title: "Call", start: start, end: start.addingTimeInterval(3600), conferencing: "https://zoom.us/j/123")
        var b = GoogleMapping.body(e, zone: berlin)
        #expect(b.conferenceData == nil && b.location == "https://zoom.us/j/123")
        e.location = "Office"
        b = GoogleMapping.body(e, zone: berlin)
        #expect(b.location == "Office" && b.description?.hasSuffix("https://zoom.us/j/123") == true)
        // a new Meet: only the createRequest
        e.conferencing = GoogleMapping.newMeetLink
        b = GoogleMapping.body(e, zone: berlin, meetRequestID: "r")
        #expect(b.conferenceData?.createRequest != nil && b.conferenceData?.entryPoints == nil && b.description?.contains("meet.google.com/new") != true)
    }

    @Test func menuBarReplyIsPerEvent() {
        let math = CalendarMath(timeZone: berlin, firstWeekday: 2)
        let fmt = Fmt(math: math, use24h: true)
        let now = RFC3339.date("2026-10-04T08:00:00Z")!
        let me = Attendee(email: "me@example.com", isMe: true, status: .needsAction)
        let org = Attendee(email: "o@example.com", isOrganizer: true, status: .confirmed)
        let google = CalendarEvent(id: "g", calendarID: "google", title: "G", start: now.addingTimeInterval(3600), end: now.addingTimeInterval(7200), status: .needsAction, attendees: [org, me])
        let ek = CalendarEvent(id: "e", calendarID: "ek", title: "E", start: now.addingTimeInterval(9000), end: now.addingTimeInterval(9600), status: .needsAction, attendees: [org, me])
        let m = MenuBarMenu.build(events: [google, ek], now: now, fmt: fmt, canRespondTo: { $0.calendarID == "google" }, guestAddresses: { _ in [] }) { _ in "#000000" }
        let rows = m.rows
        #expect(rows.first { $0.event.id == "g" }?.hint == .guests && rows.first { $0.event.id == "e" }?.hint == nil)
    }
}
