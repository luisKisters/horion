import Testing
@testable import HorionKit

/// design/mockup-v20 round 1: Flat Tab through the event panel.
@Suite("Panel tab order")
struct PanelTabOrderTests {
    func ctx(_ rows: [EditorRow] = [.title, .when], adds: [EditorRow] = [], _ change: (inout PanelStopContext) -> Void = { _ in }) -> PanelStopContext {
        var c = PanelStopContext(rows: rows)
        c.adds = adds
        change(&c)
        return c
    }

    @Test func everyControlTopToBottomThenTheTitlesMenusAndTheFoot() {
        #expect(PanelTabOrder.stops(ctx(adds: [.participants, .notes]) { $0.foot = .save })
                == [.title, .date, .start, .end, .allDay, .add(.participants), .add(.notes), .more, .calendar, .save])
        // a new event: the empty rows are stops where they stand
        #expect(PanelTabOrder.stops(ctx([.title, .when, .calendar, .call, .location, .notes], adds: [.call, .notes]) { $0.foot = .save })
                == [.title, .date, .start, .end, .allDay, .calendar, .add(.call), .place, .add(.notes), .more, .save])
        let full = ctx(EditorRow.allCases.filter { $0 != .calendar }) { c in
            c.isAllDay = true; c.canRespond = true; c.call = .linkAndJoin; c.hasPlace = true
            c.addsGuest = true; c.guests = [1, 2]; c.moreGuests = true; c.foot = .send
        }
        #expect(PanelTabOrder.stops(full) == [.title, .date, .end, .allDay, .going, .link, .join, .place, .maps, .add(.participants), .person(1), .person(2), .moreGuests,
                                              .repeats, .notes, .reminders, .busy, .visibility, .more, .calendar, .saveQuiet, .save])
        // an invitation: my own fields, Join, the map and the more menu
        let invited = ctx([.title, .when, .call, .location, .notes, .reminders]) { $0.canEdit = false; $0.call = .joinOnly; $0.hasPlace = true }
        #expect(PanelTabOrder.stops(invited) == [.join, .maps, .reminders, .more, .calendar])
        #expect(PanelTabOrder.stops(ctx { $0.canEdit = false; $0.writable = false }) == [.more])
    }

    @Test func aRuleOnlyTheWebsiteCanChangeKeepsTheRepeatRowAStop() {
        #expect(!PanelTabOrder.stops(ctx([.repeats]) { $0.ruleEditable = false }).contains(.repeats))
        let l = PanelTabOrder.stops(ctx([.repeats]) { $0.ruleEditable = false; $0.editOnWeb = true })
        #expect(l == [.editOnWeb, .more, .calendar] && PanelTabOrder.jump("r", in: l) == .editOnWeb)
    }

    @Test func tabWrapsAndStartsAtTheEnds() {
        let l: [PanelStop] = [.title, .allDay, .calendar]
        #expect(PanelTabOrder.step(from: .calendar, in: l, by: 1) == .title)
        #expect(PanelTabOrder.step(from: .title, in: l, by: -1) == .calendar)
        #expect(PanelTabOrder.step(from: nil, in: l, by: 1) == .title)
        #expect(PanelTabOrder.step(from: .join, in: l, by: -1) == .calendar)
        #expect(PanelTabOrder.step(from: nil, in: [], by: 1) == nil)
    }

    @Test func jumpLettersAreUniqueAndSkipI() {
        let l = PanelTabOrder.stops(ctx(EditorRow.allCases) { $0.call = .linkAndJoin; $0.canRespond = true })
        let letters = l.compactMap(\.jumpLetter)
        #expect(Set(letters).count == letters.count && !letters.contains("i"))
        #expect(PanelTabOrder.jump("k", in: l) == .calendar && PanelTabOrder.jump("c", in: l) == .link)
        // an add button has the letter of the row it opens
        let bare = PanelTabOrder.stops(ctx(adds: EditorRow.addable))
        #expect(Set(bare.compactMap(\.jumpLetter)).count == bare.count && PanelTabOrder.jump("l", in: bare) == .add(.location))
    }
}
