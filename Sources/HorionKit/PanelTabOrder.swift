import Foundation

/// One keyboard stop in the event panel (design/mockup-v20, "Flat Tab"): every field, switch, button and menu, top to bottom.
/// Close is not a stop (Esc), nor is Delete (it is in the more menu).
public enum PanelStop: Hashable, Sendable {
    case title, date, start, end, allDay, timeZone, going, link, join, place, maps, guest, guestsCard, moreGuests, repeats, editOnWeb, notes
    case reminders, busy, visibility
    /// A guest I can remove, by its place in the list.
    case person(Int)
    /// A guest taken off in a change that is not sent yet: Return puts them back.
    case restore(Int)
    /// The call row's one button: remove a Meet that is not made yet, or put back a call taken off.
    case callButton
    /// A button of the add strip (guests: also the "+" of the guest row).
    case add(EditorRow)
    /// The "…" menu, and the calendar's dot before the title.
    case more, calendar
    /// The foot's two buttons.
    case saveQuiet, save

    /// A text field: the keyboard types into it.
    public var isText: Bool {
        switch self {
        case .title, .date, .start, .end, .guest, .link, .place, .notes: true
        default: false
        }
    }

    /// Return, Space or Down opens a menu (or a new row) at this stop.
    public var opensMenu: Bool {
        switch self {
        case .timeZone, .repeats, .maps, .calendar, .busy, .visibility, .reminders, .add, .more: true
        default: false
        }
    }

    /// Option + this letter jumps to the stop (Option held shows the letters). No I: Option-I shows and hides the right column.
    /// An add button has the letter of the row it opens.
    public var jumpLetter: Character? {
        switch self {
        case .title: "t"
        case .date: "d"
        case .start: "s"
        case .end: "e"
        case .allDay: "a"
        case .timeZone: "z"
        case .repeats, .editOnWeb, .add(.repeats): "r"
        case .guest, .guestsCard, .add(.participants): "p"
        case .going: "g"
        case .link, .add(.call): "c"
        case .join: "j"
        case .place, .add(.location): "l"
        case .notes, .add(.notes): "n"
        case .reminders: "m"
        case .busy: "b"
        case .visibility: "v"
        case .more: "o"
        case .calendar: "k"
        default: nil
        }
    }
}

/// What decides which stops the panel has.
public struct PanelStopContext: Equatable, Sendable {
    /// The call row: nothing to reach, the link field, the link field and Join, Join only (read-only), or a text with one
    /// button.
    public enum Call: Equatable, Sendable { case none, link, linkAndJoin, joinOnly, button }
    /// The foot: none, Save, or "Save without sending" and Send.
    public enum Foot: Equatable, Sendable { case none, save, send }

    /// The rows the panel shows, and what is missing: a row of its own in a new event, else a button of the add strip (`EditorRows`).
    public var rows: [EditorRow]
    public var adds: [EditorRow] = []
    /// I may change the shared fields (title, time, guests, call, place, notes).
    public var canEdit = true
    /// I may change my own fields (calendar, availability, visibility, reminders).
    public var writable = true
    /// The date field takes typing (one day only).
    public var dateEditable = true
    public var isAllDay = false
    public var canRespond = false
    public var call = Call.none
    public var hasPlace = false
    /// The guest row has a "+" for one more.
    public var addsGuest = false
    /// The places in the list of the guests I can remove, of those on screen.
    public var guests: [Int] = []
    public var removedGuests = 0
    /// The list is cut: "7 more".
    public var moreGuests = false
    /// The guest field is open.
    public var guestField = false
    /// The NoGuestsCard is open in its place (a macOS Calendar event I may change): its "Open Accounts" button is a stop.
    public var guestsCard = false
    /// The repeat rule is one Horion can hold (`Recurrence.isHeld`): else the Repeat row is read-only and no stop.
    public var ruleEditable = true
    /// The Repeat row shows "Edit in Google Calendar" (a rule Horion cannot hold): that button is the row's stop.
    public var editOnWeb = false
    /// The more menu has rows for this event.
    public var hasMore = true
    public var foot = Foot.none

    public init(rows: [EditorRow]) { self.rows = rows }
}

public enum PanelTabOrder {
    /// The time zone field is hidden for now (HORION-25); its code stays for the time zone project.
    public static let showsTimeZone = false

    /// The stops in the order the panel shows them; the title row's menus come last, so that Tab wraps from them to the title.
    public static func stops(_ c: PanelStopContext) -> [PanelStop] {
        var s = c.rows.flatMap { stops($0, c) } + c.adds.filter { !c.rows.contains($0) }.map(PanelStop.add)
        if c.hasMore { s.append(.more) }
        if c.writable && !c.rows.contains(.calendar) { s.append(.calendar) }
        switch c.foot {
        case .none: break
        case .save: s.append(.save)
        case .send: s += [.saveQuiet, .save]
        }
        return s
    }

    private static func stops(_ row: EditorRow, _ c: PanelStopContext) -> [PanelStop] {
        if c.adds.contains(row) { return [.add(row)] }
        switch row {
        case .calendar: return [.calendar]
        case .title: return c.canEdit ? [.title] : []
        case .when:
            guard c.canEdit else { return [] }
            return (c.dateEditable ? [.date] : []) + (c.isAllDay ? [] : [.start, .end]) + [.allDay] + (c.isAllDay || !showsTimeZone ? [] : [.timeZone])
        case .going: return c.canRespond ? [.going] : []
        case .call:
            return switch c.call { case .none: []; case .link: [.link]; case .linkAndJoin: [.link, .join]; case .joinOnly: [.join]; case .button: [.callButton] }
        case .location: return (c.canEdit ? [.place] : []) + (c.hasPlace ? [.maps] : [])
        case .participants:
            return (c.addsGuest ? [.add(.participants)] : []) + c.guests.map(PanelStop.person) + (0..<c.removedGuests).map(PanelStop.restore)
                + (c.moreGuests ? [.moreGuests] : []) + (c.guestField ? [.guest] : []) + (c.guestsCard ? [.guestsCard] : [])
        case .repeats: return c.canEdit && c.ruleEditable ? [.repeats] : c.editOnWeb ? [.editOnWeb] : []
        case .notes: return c.canEdit ? [.notes] : []
        case .reminders: return c.writable ? [.reminders] : []
        case .availability: return c.writable ? [.busy] : []
        case .visibility: return c.writable ? [.visibility] : []
        }
    }

    /// The stop `by` steps from `from`, wrapping at both ends. From nothing (or a stop that is gone), Tab starts at the top and
    /// Shift-Tab at the bottom.
    public static func step(from: PanelStop?, in list: [PanelStop], by d: Int) -> PanelStop? {
        guard !list.isEmpty else { return nil }
        guard let from, let i = list.firstIndex(of: from) else { return d >= 0 ? list.first : list.last }
        let n = list.count
        return list[((i + d) % n + n) % n]
    }

    /// The stop for an Option + letter jump.
    public static func jump(_ letter: Character, in list: [PanelStop]) -> PanelStop? {
        list.first { $0.jumpLetter == letter }
    }
}
