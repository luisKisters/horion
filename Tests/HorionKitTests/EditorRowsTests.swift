import Testing
import Foundation
@testable import HorionKit

@Suite("v4 editor rows")
struct EditorRowsTests {
    let me = Attendee(email: "me@x.example", isMe: true), boss = Attendee(email: "b@x.example", isOrganizer: true)
    func event(allDay: Bool = false, _ change: (inout CalendarEvent) -> Void = { _ in }) -> CalendarEvent {
        let s = Date(timeIntervalSince1970: 0)
        var e = CalendarEvent(calendarID: "c", title: "", start: s, end: s.addingTimeInterval(3600), isAllDay: allDay, reminders: [10],
                              availability: EditorRows.defaultAvailability(allDay: allDay))
        change(&e)
        return e
    }
    func rows(_ e: CalendarEvent, base: CalendarEvent? = nil, isDraft: Bool = false, opened: EditorRow? = nil) -> [EditorRow] {
        EditorRows.rows(EditorContext(e, base: base, canEdit: true, isDraft: isDraft, defaultReminders: [10], opened: opened))
    }

    @Test func aRowExistsOnlyWithAValue() {
        #expect(rows(event()) == [.title, .when])
        #expect(rows(event(allDay: true)) == [.title, .when], "an all-day event is free by default")
        let full = event { e in
            e.attendees = [boss, me]; e.conferencing = "https://zoom.us/j/1"; e.location = "Hall"; e.notes = "Bring plates."
            e.recurrence = Recurrence(frequency: .daily); e.reminders = [10, 60]; e.availability = .free; e.visibility = .private
        }
        #expect(rows(full) == EditorRow.allCases.filter { $0 != .calendar })
        // the calendar's own reminders, no reminder, my own entry alone and Google's Meet text are no values
        #expect(rows(event { $0.reminders = []; $0.attendees = [me]; $0.notes = MeetNotes.boilerplate("abc-defg-hij") }) == [.title, .when, .call])
        #expect(rows(event(allDay: true) { $0.availability = .busy }).contains(.availability))
    }

    @Test func goingOnlyForAnInvitationFromSomeoneElse() {
        #expect(rows(event { $0.attendees = [boss, me] }).contains(.going))
        #expect(!rows(event { $0.attendees = [boss, me] }, isDraft: true).contains(.going))
        #expect(!rows(event { $0.attendees = [Attendee(email: "me@x.example", isOrganizer: true, isMe: true), Attendee(email: "o@x.example")] }).contains(.going))
    }

    @Test func theAddStripHasWhatIsMissing() {
        func adds(_ e: CalendarEvent, canEdit: Bool = true, opened: EditorRow? = nil) -> [EditorRow] {
            EditorRows.adds(EditorContext(e, canEdit: canEdit, isDraft: false, opened: opened))
        }
        #expect(adds(event()) == [.participants, .call, .location, .repeats, .notes])
        #expect(adds(event { $0.location = "Hall"; $0.attendees = [me, boss] }) == [.call, .repeats, .notes])
        #expect(adds(event(), opened: .notes) == [.participants, .call, .location, .repeats])
        #expect(adds(event(), canEdit: false).isEmpty)
    }

    @Test func aNewEventNamesWhatItDoesNotHave() {
        func shown(isDraft: Bool, _ change: (inout CalendarEvent) -> Void = { _ in }) -> [EditorRow] {
            EditorRows.shown(EditorContext(event(change), canEdit: true, isDraft: isDraft, defaultReminders: [10], choosesCalendar: true))
        }
        #expect(shown(isDraft: true) == [.title, .when, .calendar, .call, .location, .participants, .repeats, .notes])
        #expect(shown(isDraft: true) { $0.location = "Hall"; $0.notes = "a" } == shown(isDraft: true), "a filled row stands where the empty one stood")
        #expect(shown(isDraft: false) == [.title, .when])
    }

    @Test func openedAndRemovedValuesKeepTheirRow() {
        #expect(rows(event(), opened: .location) == [.title, .when, .location])
        #expect(rows(event(), base: event { $0.conferencing = "https://zoom.us/j/1" }) == [.title, .when, .call], "removed, not sent yet: it can be put back")
    }

    @Test func anEmptyNewEvent() {
        #expect(EditorRows.isEmpty(event { $0.title = "  " }, newMeet: false))
        #expect(!EditorRows.isEmpty(event(), newMeet: true) && !EditorRows.isEmpty(event { $0.attendees = [boss] }, newMeet: false))
        #expect(!EditorRows.isEmpty(event { $0.title = "A" }, newMeet: false) && !EditorRows.isEmpty(event { $0.notes = "a" }, newMeet: false))
    }

    @Test func sharedFieldsAreTheOnesToSend() {
        let s = Date(timeIntervalSince1970: 0)
        let a = CalendarEvent(calendarID: "c", title: "A", start: s, end: s.addingTimeInterval(3600),
                              attendees: [Attendee(email: "me@x.example", isOrganizer: true, isMe: true), Attendee(email: "o@x.example")])
        var b = a
        b.reminders = [5, 30]; b.colorHex = "#5FB97E"; b.calendarID = "d"; b.availability = .free
        #expect(!EditorRows.sharedChanged(a, b))
        b.attendees[1].status = .declined
        #expect(!EditorRows.sharedChanged(a, b))
        b.location = "Market Hall"
        #expect(EditorRows.sharedChanged(a, b))
        var c = a; c.attendees.removeLast()
        #expect(EditorRows.sharedChanged(a, c))
        let p = EditorRows.personal(of: b, onto: a)
        #expect(p.reminders == [5, 30] && p.calendarID == "d" && p.location.isEmpty)
    }

    @Test func participantTexts() {
        let list = [Attendee(email: "me@x.example", isOrganizer: true, isMe: true, status: .confirmed), Attendee(email: "m@x.example", name: "Mara", status: .confirmed),
                    Attendee(email: "j@x.example", name: "Jonas", status: .tentative), Attendee(email: "d@x.example", status: .declined),
                    Attendee(email: "s@x.example", isOptional: true)]
        #expect(EditorRows.replySummary(list) == "2 yes, 1 maybe, 1 no, 1 open")
        #expect(EditorRows.participantCount(5) == "5 people" && EditorRows.participantCount(1) == "1 person")
        #expect(EditorRows.names(list) == "Mara, Jonas and 2 more" && EditorRows.names(Array(list.prefix(3))) == "Mara and Jonas")
        #expect(EditorRows.role(list[0]) == "organiser · you" && EditorRows.role(list[4]) == "optional" && EditorRows.role(list[1]).isEmpty)
    }

    @Test func reminderLabelsAndToggling() {
        #expect(Reminders.choices.map(Reminders.label) == ["At start", "5 min before", "10 min before", "15 min before", "30 min before", "1 hour before", "1 day before"])
        #expect(Reminders.amount(120) == "2 hours" && Reminders.amount(2880) == "2 days")
        #expect(Reminders.text([10]) == "10 min before" && Reminders.text([10, 60]) == "10 min, 1 hour before" && Reminders.text([0]) == "At start")
        #expect(Reminders.toggled([10], 60) == [10, 60] && Reminders.toggled([10, 60], 10) == [60] && Reminders.toggled([60], 5) == [5, 60])
    }

    @Test func meetNotesHideAndKeepTheBlock() {
        let notes = "Everyone brings something.\n\n" + MeetNotes.boilerplate("cmv-hjhb-qgb")
        let v = MeetNotes.visible(notes)
        #expect(v.hidden && v.text == "Everyone brings something.")
        let edited = MeetNotes.replacingVisible(in: notes, with: "Bring plates.")
        #expect(edited == "Bring plates.\n\n" + MeetNotes.boilerplate("cmv-hjhb-qgb") && MeetNotes.visible(edited).text == "Bring plates.")
        #expect(MeetNotes.replacingVisible(in: "plain", with: "new") == "new" && !MeetNotes.visible("plain").hidden)
    }

    @Test func placeSuggestions() {
        let r = PlaceSuggestion.filter(PlaceSuggestion.demo, "Mark")
        #expect(r.count == 5 && r.first?.text == "Northwind Studio, 40 Market Street")
        #expect(PlaceSuggestion.filter(PlaceSuggestion.demo, "M").isEmpty)
        #expect(PlaceSuggestion.filter(PlaceSuggestion.demo, "Market Hall, 42 Station Road").isEmpty)
    }

    @Test func trailingNewLinesSurviveTheHiddenBlock() {
        let notes = MeetNotes.replacingVisible(in: "Hi.\n\n" + MeetNotes.boilerplate("abc-defg-hij"), with: "Hi.\n")
        #expect(MeetNotes.visible(notes) == ("Hi.\n", true))
        let two = MeetNotes.replacingVisible(in: notes, with: "Hi.\n\n")
        #expect(MeetNotes.visible(two).text == "Hi.\n\n")
    }

    @Test func callLinksComeOutOfText() {
        #expect(CallLink.removingCalls(from: "Agenda in the doc.\nJoin: https://zoom.us/j/123") == "Agenda in the doc.")
        #expect(CallLink.removingCalls(from: "Room 4 (meet.google.com/abc-defg-hij)") == "Room 4")
        #expect(CallLink.removingCalls(from: "See https://example.com/agenda") == "See https://example.com/agenda")
    }
}

