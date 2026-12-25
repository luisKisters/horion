import Testing
import Foundation
import HorionKit
@testable import Horion

/// HORION-25: the Repeat menu's follow-up to PR #63. The questions a rule change asks, the held rule, and the Google rule cache.
@MainActor
@Suite("Repeat follow-up")
struct RepeatFollowUpTests {
    let zone = DemoDataV4.math.timeZone

    func flatDinner(_ m: AppModel) throws -> CalendarEvent {
        let wg = try #require(m.event(id: "v4.wg"))
        m.select(eventID: wg.id)
        return wg
    }

    /// Flat dinner (guests, I organise it) made a stored weekly series; its second occurrence is selected.
    func flatDinnerSeries(_ m: AppModel) throws -> (DemoStore, CalendarEvent) {
        let demo = try #require(m.store as? DemoStore)
        var wg = try #require(m.event(id: "v4.wg"))
        wg.recurrence = Recurrence(frequency: .weekly)
        try demo.update(wg, span: .all)
        let second = try #require(demo.series(of: wg).sorted { $0.start < $1.start }.dropFirst().first)
        m.select(eventID: second.id)
        return (demo, second)
    }

    /// HORION-88: no calendar takes a single occurrence, so the series goes and Horion says so.
    @Test func anotherCalendarTakesTheWholeSeries() throws {
        let m = makeModelV4(), demo = try #require(m.store as? DemoStore)
        var wg = try #require(m.event(id: "v4.wg"))
        wg.attendees = []; wg.recurrence = Recurrence(frequency: .weekly)
        try demo.update(wg, span: .all)
        m.select(eventID: wg.id)
        m.setSelectedCalendar(DemoDataV4.club)
        #expect(demo.series(of: wg).count > 2 && demo.series(of: wg).allSatisfy { $0.calendarID == DemoDataV4.club })
        #expect(m.toast?.text.hasPrefix("The whole series moved to ") == true)
    }

    /// HORION-82: the demo calendar does as Google and macOS do.
    @Test(arguments: [EditSpan.all, .future]) func aMovedWeekdayMovesInTheRule(span: EditSpan) throws {
        let m = makeModelV4(), demo = try #require(m.store as? DemoStore), cal = m.math.calendar
        let wg = try #require(m.event(id: "v4.wg"))      // a Sunday
        var both = wg
        both.recurrence = Recurrence(frequency: .weekly, weekdays: [1, 3])
        try demo.update(both, span: .all)
        let days = { demo.series(of: wg).sorted { $0.start < $1.start }.prefix(6).map { cal.component(.weekday, from: $0.start) } }
        try #require(days() == [1, 3, 1, 3, 1, 3])
        var e = try #require(demo.series(of: wg).sorted { $0.start < $1.start }.dropFirst(2).first)
        e.start = m.math.addDays(e.start, -1); e.end = m.math.addDays(e.end, -1)
        try demo.update(e, span: span)
        #expect(days() == (span == .all ? [7, 3, 7, 3, 7, 3] : [1, 3, 7, 3, 7, 3]))
        #expect(demo.series(of: wg).max { $0.start < $1.start }?.recurrence?.weekdays == [3, 7])
    }

    /// The rules of macOS calendars, also those that the Repeat menu cannot show.
    @Test(arguments: ["FREQ=WEEKLY;BYDAY=MO,WE;COUNT=5", "FREQ=MONTHLY;BYDAY=2MO;INTERVAL=2", "FREQ=MONTHLY;BYDAY=-1FR", "FREQ=MONTHLY;BYMONTHDAY=13;UNTIL=20270101T100000Z", "FREQ=YEARLY;BYDAY=1MO;BYMONTH=11"])
    func aRuleOfMacOSComesBackAsItWas(line: String) {
        let r = EventKitStore.convert(EventKitStore.rule(line: "RRULE:" + line))
        #expect(RRule.lines(r, zone: .current).first.map { Set($0.dropFirst(6).split(separator: ";")) } == Set(line.split(separator: ";")))
    }

    /// G16: "Does not repeat" on the last occurrence asks first, as it changes the occurrences before it too.
    @Test func ruleChangeOnTheLastOccurrenceAsks() throws {
        let m = makeModelV4()
        let e = m.layout.timed.flatMap { $0 }.map(\.event).first { m.editorCanEdit($0) && !$0.isAllDay && !$0.isRecurring && $0.attendees.isEmpty }!
        m.select(eventID: e.id)
        var weekly = try #require(RepeatRules.rule(.weekly, start: e.start, math: m.math))
        weekly.until = m.math.addDays(e.start, 8)
        m.setSelectedRecurrence(weekly)
        let made = try #require(m.selectedEvent)
        let last = try #require(m.store.series(of: made).max { $0.start < $1.start })
        try #require(m.store.series(of: last).count == 2 && !m.deleteOffersFollowing(last))
        m.select(eventID: last.id)
        m.setSelectedRecurrence(nil)
        #expect(m.overlay == .editRecurring(last.id) && m.edits.recurringEdit?.rule == true, "asked, not saved")
        #expect(m.store.series(of: last).count == 2)
    }

    /// G17: a rule change of an event with guests is held with the other edits; Send update writes both once, with the new rule.
    @Test func ruleChangeIsHeldWithTheOtherEdits() throws {
        let m = makeModelV4()
        let (demo, wg) = try flatDinnerSeries(m)
        try #require(m.buffersUpdates(wg))
        let notices = demo.notices.count
        m.setSelectedTitle("Flat dinner and games")
        m.setSelectedRecurrence(RepeatRules.rule(.daily, start: wg.start, math: m.math))
        #expect(demo.notices.count == notices && m.overlay == nil, "nothing written, nobody mailed")
        #expect(m.selectedUnsent?.edited.recurrence?.frequency == .daily && m.selectedUnsent?.edited.title == "Flat dinner and games")
        m.sendUnsent(notify: true)
        #expect(m.overlay == .editRecurring(wg.id) && m.edits.recurringEdit?.rule == true && m.spanChoices(wg.id) == [.cancel, .future, .all])
        m.chooseEdit(wg.id, .all)
        #expect(demo.notices.count == notices + 1 && demo.notices.last.map { $0.kind == "update" && $0.notify } == true)
        let now = try #require(m.selectedEvent)
        let saved = try #require(m.store.series(of: now).first)
        #expect(saved.recurrence?.frequency == .daily && saved.title == "Flat dinner and games" && m.selectedUnsent == nil)
        #expect(m.toast?.text == "Update sent")
    }

    /// Q13: Esc drops the custom steps; Return writes them.
    @Test func escCancelsTheCustomStepsAndReturnSavesThem() throws {
        let m = makeModelV4()
        let e = m.layout.timed.flatMap { $0 }.map(\.event).first { m.editorCanEdit($0) && !$0.isAllDay && !$0.isRecurring && $0.attendees.isEmpty }!
        m.select(eventID: e.id)
        m.setSelectedRecurrence(RepeatRules.rule(.weekly, start: e.start, math: m.math))
        let rule = m.selectedEvent?.recurrence
        let r = KeyRouter()
        func key(_ code: UInt16) -> Bool { r.handle(KeyInput(characters: "", keyCode: code), typing: false, window: nil, model: m) }
        m.focusPanelStop(.repeats)
        m.openRepeatMenu(byKeyboard: true)
        m.panelMenus.highlight = "rep:every"
        #expect(key(ShortcutResolver.keyRight) && m.selectedEvent?.recurrence?.interval == 2)
        #expect(key(ShortcutResolver.keyEscape) && m.panelMenus.open == nil && m.edits.heldRule == nil)
        #expect(m.selectedEvent?.recurrence == rule && m.store.series(of: m.selectedEvent!).allSatisfy { $0.recurrence == rule })
        m.openRepeatMenu(byKeyboard: true)
        m.panelMenus.highlight = "rep:every"
        #expect(key(ShortcutResolver.keyRight) && key(ShortcutResolver.keyReturn) && m.panelMenus.open == nil)
        #expect(m.store.series(of: m.selectedEvent!).allSatisfy { $0.recurrence?.interval == 2 })
    }

    /// A moved occurrence keeps the id of its old day; a new rule must not give that day the same id again.
    @Test func newRuleGivesEveryOccurrenceItsOwnID() throws {
        let m = makeModelV4()
        let (demo, next) = try flatDinnerSeries(m)
        var moved = next
        moved.start = m.math.addDays(next.start, 1); moved.end = m.math.addDays(next.end, 1)
        try demo.update(moved, span: .this)
        moved.recurrence = Recurrence(frequency: .daily)
        try demo.update(moved, span: .all)
        let ids = demo.series(of: moved).map(\.id)
        #expect(Set(ids).count == ids.count && ids.filter { $0 == moved.id }.count == 1)
    }

    /// A held edit sent with "This event" changes that occurrence only: an old rule in it does not make the series again.
    @Test func thisEventKeepsTheSeriesRule() throws {
        let m = makeModelV4()
        let demo = try #require(m.store as? DemoStore)
        let wg = try flatDinner(m)
        let count = demo.series(of: wg).count
        var e = wg
        e.title = "Dinner"
        e.recurrence = Recurrence(frequency: .daily)
        try demo.update(e, span: .this)
        #expect(demo.series(of: wg).count == count && demo.events(in: DateInterval(start: wg.start, duration: 60)).first { $0.id == wg.id }?.recurrence == wg.recurrence)
    }

    /// The Repeat menu waits for a Google occurrence's rule: no edit on a guessed one.
    @Test func repeatMenuWaitsForTheRule() throws {
        let m = makeModelV4()
        let demo = try #require(m.store as? DemoStore)
        // an occurrence as Google's look before their series' rule is read
        var e = try flatDinner(m)
        e.id = "v4.wg.unread"; e.recurrence = nil
        #expect(m.ruleNotLoaded(e))
        try demo.create(e, notify: false)
        m.select(eventID: e.id)
        try #require(m.selectedEvent?.recurrence == nil && m.selectedEvent?.seriesID != nil)
        m.openRepeatMenu()
        #expect(m.panelMenus.open == nil && !m.ruleEditable(e))
        m.setSelectedRecurrence(RepeatRules.rule(.daily, start: e.start, math: m.math))
        #expect(m.overlay == nil && m.selectedUnsent == nil)
    }

    /// The event being created holds the custom steps too (Esc drops them); saving it with the menu open keeps them.
    @Test func newEventSavedWithTheMenuOpenKeepsTheSteps() throws {
        let m = makeModelV4()
        let s = m.math.date(on: m.visibleStart, minutes: 7 * 60)
        let d = try #require(m.createEvent(start: s, end: s.addingTimeInterval(1800)))
        m.setSelectedTitle("Stretch")
        m.openRepeatMenu(byKeyboard: true)
        m.stepCustomRepeat("rep:every", by: 1)
        #expect(m.draft?.recurrence == nil && m.selectedEvent?.recurrence?.interval == 2, "held, shown")
        m.saveDraft(notify: false)
        let made = m.store.searchCorpus(around: s).filter { $0.title == "Stretch" }
        #expect(made.count > 1 && made.allSatisfy { $0.recurrence?.interval == 2 } && m.draft?.id != d.id)
    }

    /// A change held before Google read the series' rule gets the rule when it arrives: the Repeat menu opens then.
    @Test func heldChangeGetsTheRuleReadLater() throws {
        let m = makeModelV4()
        let demo = try #require(m.store as? DemoStore)
        var e = try flatDinner(m)
        e.id = "v4.wg.unread"; e.recurrence = nil
        try demo.create(e, notify: false)
        m.select(eventID: e.id)
        m.setSelectedTitle("Dinner")
        try #require(m.selectedUnsent?.base.recurrence == nil)
        e.recurrence = Recurrence(frequency: .weekly)
        try demo.update(e, span: .all)        // the rule arrives
        #expect(m.selectedUnsent?.edited.recurrence == e.recurrence && m.selectedUnsent?.edited.title == "Dinner")
        m.openRepeatMenu()
        #expect(m.panelMenus.open == .repeats)
    }

    /// #77 review: the stored rule changes (elsewhere) while a title edit is held: Send update must not write the old rule back.
    @Test func heldCopiesFollowAStoredRuleChange() throws {
        let m = makeModelV4()
        let (demo, wg) = try flatDinnerSeries(m)
        m.setSelectedTitle("Dinner")
        try #require(m.selectedUnsent?.base.recurrence == Recurrence(frequency: .weekly))
        var now = wg
        now.recurrence = Recurrence(frequency: .daily)
        try demo.update(now, span: .all)       // changed on another device
        #expect(m.selectedUnsent?.base.recurrence?.frequency == .daily && m.selectedUnsent?.edited.recurrence?.frequency == .daily)
        #expect(m.selectedUnsent?.edited.title == "Dinner")
    }

    /// #77 review: a held rule change taken back is not undone by the screen's older copy.
    @Test func heldRuleTakenBackStays() throws {
        let m = makeModelV4()
        let (_, wg) = try flatDinnerSeries(m)
        m.setSelectedTitle("Dinner")
        m.setSelectedRecurrence(RepeatRules.rule(.daily, start: wg.start, math: m.math))
        m.setSelectedRecurrence(wg.recurrence)
        #expect(m.selectedUnsent?.edited.recurrence == wg.recurrence && m.selectedUnsent?.base.recurrence == wg.recurrence)
    }

    /// "Does not repeat" chosen on a series event reads "Does not repeat" (in the question and held), "Repeats" only while unread.
    @Test func noRepeatChosenIsNamed() throws {
        let m = makeModelV4()
        let e = m.layout.timed.flatMap { $0 }.map(\.event).first { m.editorCanEdit($0) && !$0.isAllDay && !$0.isRecurring && $0.attendees.isEmpty }!
        m.select(eventID: e.id)
        m.setSelectedRecurrence(RepeatRules.rule(.weekly, start: e.start, math: m.math))
        let made = try #require(m.selectedEvent)
        let second = try #require(m.store.series(of: made).sorted { $0.start < $1.start }.dropFirst().first)
        m.select(eventID: second.id)
        m.setSelectedRecurrence(nil)
        try #require(m.edits.recurringEdit?.rule == true)
        let asked = try #require(m.edits.recurringEdit?.edited), shown = try #require(m.selectedEvent)
        #expect(m.repeatText(asked) == nil && m.repeatText(shown) == nil)
        m.chooseEdit(second.id, .cancel)
        let (_, wg) = try flatDinnerSeries(m)
        m.setSelectedRecurrence(nil)       // held: guests
        let held = try #require(m.selectedEvent)
        #expect(m.selectedUnsent != nil && m.repeatText(held) == nil)
        var unread = wg
        unread.id = "v4.wg.unread"; unread.recurrence = nil
        #expect(m.repeatText(unread) == "Repeats")
    }

    /// #77 review: a held "Does not repeat" can be changed again: the Repeat menu still opens.
    @Test func heldNoRepeatCanBeChangedAgain() throws {
        let m = makeModelV4()
        _ = try flatDinnerSeries(m)
        m.setSelectedRecurrence(nil)
        try #require(m.selectedUnsent != nil && m.selectedEvent?.recurrence == nil)
        m.openRepeatMenu()
        #expect(m.panelMenus.open == .repeats)
    }

    /// #77 review: typing in another field while the Repeat menu holds steps does not write them; Esc still drops them.
    @Test func otherEditsDoNotTakeTheHeldSteps() throws {
        let m = makeModelV4()
        let s = m.math.date(on: m.visibleStart, minutes: 7 * 60)
        _ = try #require(m.createEvent(start: s, end: s.addingTimeInterval(1800)))
        m.openRepeatMenu(byKeyboard: true)
        m.stepCustomRepeat("rep:every", by: 1)
        m.setSelectedTitle("Stretch")
        #expect(m.draft?.recurrence == nil && m.draft?.title == "Stretch")
        m.cancelPanelMenu()
        #expect(m.selectedEvent?.recurrence == nil)
    }

    // MARK: Google

    /// A store on the demo server whose "wg" series has a main event with `rule` (the demo server keeps no main events).
    /// `patchIgnored`: a PATCH is answered but the server keeps its copy of the occurrences (so the next sync brings no change);
    /// a new rule for the main event is kept, as Google does.
    func google(rule: LockedRule, patchFails: Bool = false, patchIgnored: Bool = false, gate: Gate? = nil, patchGate: Gate? = nil) async -> (GoogleStore, DemoGoogleServer, FakeHTTPClient) {
        let server = DemoGoogleServer(), first = LockedFlag()
        let http = FakeHTTPClient { r in
            if r.method == "GET" && r.path.hasSuffix("/events/wg") {
                if first.take() { gate?.wait() }        // the reads after it are answered
                let start = GDateTime(dateTime: "2026-10-04T19:00:00+02:00", timeZone: "Europe/Berlin")
                let main = GEvent(id: "wg", summary: "Flat dinner", start: start, end: start, recurrence: [rule.value])
                return ((try? JSONEncoder().encode(main)) ?? Data(), 200)
            }
            if r.method == "PATCH" { patchGate?.wait() }
            if patchFails && r.method == "PATCH" { return (Data(), 500) }
            if patchIgnored && r.method == "PATCH" {
                if r.path.hasSuffix("/events/wg"), let new = (r.json?["recurrence"] as? [String])?.first { rule.value = new }
                return (r.body ?? Data(), 200)
            }
            return server.handle(r)
        }
        let s = GoogleStore(email: DemoGoogleServer.email, api: GoogleCalendarAPI(http: http, token: { "t" }), zone: zone)
        s.deliver = GoogleStore.taskDeliver
        s.sync(); await s.idle()
        return (s, server, http)
    }
    func wg(_ s: GoogleStore) -> CalendarEvent? { s.searchCorpus(around: .now).first { $0.id.hasSuffix("/wg") } }

    /// #77 review: a held rule change goes through Send update's path: when Google refuses it, the held edits stay for a retry.
    @Test func refusedRuleChangeStaysHeld() async throws {
        let (s, _, _) = await google(rule: LockedRule("RRULE:FREQ=WEEKLY;BYDAY=SU"), patchFails: true)
        let composite = CompositeStore(base: DemoStore())
        composite.add(s)
        let m = AppModel(store: composite, options: LaunchOptions.parse(["Horion", "--fixture", "v4", "--freeze-clock"]), persist: false)
        s.loadRecurrence(try #require(wg(s))); await s.idle()
        m.storeChanged()
        let e = try #require(wg(s))
        m.select(eventID: e.id)
        try #require(m.selectedEvent?.recurrence?.frequency == .weekly && m.buffersUpdates(e))
        m.setSelectedTitle("Dinner")
        m.setSelectedRecurrence(Recurrence(frequency: .daily))
        try #require(m.selectedUnsent?.edited.recurrence?.frequency == .daily)
        m.sendUnsent(notify: true)
        await s.idle()
        #expect(m.selectedUnsent?.edited.recurrence?.frequency == .daily && m.selectedUnsent?.edited.title == "Dinner")
        #expect(m.toast?.text.hasSuffix("Your changes are kept.") == true)
    }

    @Test func failedRuleChangeShowsTheOldRule() async throws {
        let (s, _, _) = await google(rule: LockedRule("RRULE:FREQ=WEEKLY;BYDAY=SU"), patchFails: true)
        s.onError = { _ in }
        s.loadRecurrence(try #require(wg(s))); await s.idle()
        var e = try #require(wg(s))
        try #require(e.recurrence?.frequency == .weekly)
        e.recurrence = Recurrence(frequency: .daily)
        _ = try s.update(e, span: .all, notify: false)
        await s.idle()
        #expect(wg(s)?.recurrence?.frequency == .weekly)
    }

    @Test func ruleChangedElsewhereIsReadAgain() async throws {
        let rule = LockedRule("RRULE:FREQ=WEEKLY;BYDAY=SU")
        let (s, server, _) = await google(rule: rule)
        s.loadRecurrence(try #require(wg(s))); await s.idle()
        try #require(wg(s)?.recurrence?.frequency == .weekly)
        // changed on Google's website: a new rule, and the occurrences come again in the next round
        rule.value = "RRULE:FREQ=DAILY"
        let body = try JSONEncoder().encode(GEvent(location: "The new flat"))
        _ = server.handle(FakeHTTPClient.Sent(method: "PATCH", url: GoogleCalendarAPI.base.appendingPathComponent("calendars/\(DemoDataV4.personal)/events/wg"), body: body))
        s.sync(); await s.idle()
        #expect(wg(s)?.recurrence?.frequency == .daily)
    }

    @Test func aSlowRuleReadDoesNotUndoANewerChange() async throws {
        let gate = Gate()
        let (s, _, http) = await google(rule: LockedRule("RRULE:FREQ=WEEKLY;BYDAY=SU"), patchIgnored: true, gate: gate)
        var e = try #require(wg(s))
        s.loadRecurrence(e)
        defer { gate.open() }
        // the change reads the main event too: only once this read waits at the gate is it the one that is held back
        try await waitOnMainLoop("the read waits at the gate") { gate.isReached }
        e.recurrence = Recurrence(frequency: .daily)
        _ = try s.update(e, span: .all, notify: false)
        try await waitOnMainLoop("the change is on its way") { http.sent.contains { $0.method == "PATCH" } }
        gate.open()
        await s.idle()
        #expect(wg(s)?.recurrence?.frequency == .daily)
    }

    /// #77 review: a read that starts after the rule change but answers before Google took it brings the old rule. Once
    /// Google takes the change, the new rule is shown again.
    @Test func aRuleReadDuringTheWriteDoesNotUndoIt() async throws {
        let gate = Gate()
        let (s, server, http) = await google(rule: LockedRule("RRULE:FREQ=WEEKLY;BYDAY=SU"), patchIgnored: true, patchGate: gate)
        s.loadRecurrence(try #require(wg(s))); await s.idle()
        var e = try #require(wg(s))
        try #require(e.recurrence?.frequency == .weekly)
        let reads = { http.sent.filter { $0.method == "GET" && $0.path.hasSuffix("/events/wg") }.count }
        let before = reads()
        e.recurrence = Recurrence(frequency: .daily)
        _ = try s.update(e, span: .all, notify: false)    // the PATCH waits at the gate
        // the occurrences change elsewhere: the next round reads the rule again, and Google still has the old one
        let body = try JSONEncoder().encode(GEvent(location: "The new flat"))
        _ = server.handle(FakeHTTPClient.Sent(method: "PATCH", url: GoogleCalendarAPI.base.appendingPathComponent("calendars/\(DemoDataV4.personal)/events/wg"), body: body))
        s.sync()
        defer { gate.open() }
        try await waitOnMainLoop("the rule was read again") { reads() >= before + 2 && !s.isSyncing && s.inFlight <= 1 }
        gate.open()
        await s.idle()
        #expect(wg(s)?.recurrence?.frequency == .daily)
    }

    /// A changed occurrence makes Horion read the series' rule again. The same rule is no second change of the events.
    @Test func readingTheSameRuleAgainIsNoNews() async throws {
        let (s, server, _) = await google(rule: LockedRule("RRULE:FREQ=WEEKLY;BYDAY=SU"))
        s.loadRecurrence(try #require(wg(s))); await s.idle()
        try #require(wg(s)?.recurrence != nil)
        let body = try JSONEncoder().encode(GEvent(location: "The new flat"))
        _ = server.handle(FakeHTTPClient.Sent(method: "PATCH", url: GoogleCalendarAPI.base.appendingPathComponent("calendars/\(DemoDataV4.personal)/events/wg"), body: body))
        var told = 0
        s.onChange = { told += 1 }
        s.sync(); await s.idle()
        #expect(told == 1 && wg(s)?.location == "The new flat" && wg(s)?.recurrence != nil)
    }

    /// G19: a new series is shown once on its first day: Google's answer to the insert (the main event) gives way to the
    /// occurrences the next sync brings (`singleEvents`).
    @Test func newSeriesShowsItsFirstDayOnce() async throws {
        let server = DemoGoogleServer()
        let inserted = LockedRule("")
        let http = FakeHTTPClient { r in
            let answer = server.handle(r)
            if r.method == "POST", let g = try? JSONDecoder().decode(GEvent.self, from: answer.0), let id = g.id { inserted.value = id }
            // like Google: the round lists the new series' first occurrence, not its main event
            if r.method == "GET" && r.query["syncToken"] != nil && r.path.contains(DemoDataV4.personal) && !inserted.value.isEmpty,
               var page = try? JSONDecoder().decode(GEventsPage.self, from: answer.0) {
                page.items = (page.items ?? []).map { g in
                    guard g.id == inserted.value else { return g }
                    var i = g
                    i.id = "\(inserted.value)_20261012T080000Z"; i.recurringEventId = inserted.value; i.recurrence = nil
                    return i
                }
                return ((try? JSONEncoder().encode(page)) ?? Data(), 200)
            }
            return answer
        }
        let s = GoogleStore(email: DemoGoogleServer.email, api: GoogleCalendarAPI(http: http, token: { "t" }), zone: zone)
        s.deliver = GoogleStore.taskDeliver
        s.sync(); await s.idle()
        let start = DemoDataV4.now.addingTimeInterval(7 * 86400)
        _ = try s.create(CalendarEvent(calendarID: "google:\(DemoGoogleServer.email)/\(DemoDataV4.personal)", title: "Yoga", start: start,
                                       end: start.addingTimeInterval(3600), recurrence: Recurrence(frequency: .weekly)), notify: false)
        await s.idle()
        s.sync(); await s.idle()
        #expect(s.searchCorpus(around: .now).filter { $0.title == "Yoga" }.count == 1)
    }
}

final class LockedRule: @unchecked Sendable {
    private let lock = NSLock()
    private var v: String
    init(_ v: String) { self.v = v }
    var value: String {
        get { lock.withLock { v } }
        set { lock.withLock { v = newValue } }
    }
}
