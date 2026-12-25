import AppKit
import HorionKit

/// The event panel by keyboard (design/mockup-v20 round 1, "Flat Tab"): Tab and Shift-Tab go through every field, switch, button
/// and menu, top to bottom, and wrap. Space or Return uses the stop (flips All day, opens a menu); Down opens a menu too. In a
/// menu: Up and Down move, Return or Space picks, Esc closes. Option shows a letter on each stop; Option + the letter jumps there
/// (outside a text field only: there Option types characters, @ on a German keyboard is Option-L).
extension PanelFocus {
    var stop: PanelStop {
        switch self {
        case .title: .title
        case .date: .date
        case .start: .start
        case .end: .end
        case .place: .place
        case .guest: .guest
        case .video: .link
        case .notes: .notes
        }
    }
}

extension PanelStop {
    var focus: PanelFocus? {
        switch self {
        case .title: .title
        case .date: .date
        case .start: .start
        case .end: .end
        case .place: .place
        case .guest: .guest
        case .link: .video
        case .notes: .notes
        default: nil
        }
    }
}

extension PanelFocus {
    /// The row that shows only while it has a value or this field has the keyboard.
    var row: EditorRow? {
        switch self {
        case .place: .location
        case .guest: .participants
        case .notes: .notes
        default: nil
        }
    }
}

extension AppModel {
    /// The panel's stops for the open event.
    func panelStopContext(_ e: CalendarEvent) -> PanelStopContext {
        let context = editorContext(e)
        var c = PanelStopContext(rows: EditorRows.shown(context))
        c.adds = panelAdds(e)
        c.canEdit = context.canEdit
        c.writable = isWritable(e)
        c.isAllDay = e.isAllDay
        c.canRespond = canRespond(e)
        // the same cases, in the same order, as `PanelCallRow`
        let base = edits.unsent[e.id]?.base
        c.call = context.newMeet ? .button
            : CallLink.parse(e) != nil ? (c.canEdit ? .linkAndJoin : .joinOnly)
            : c.canEdit && (panelMenus.opened == .call || callLinkText(e) != nil) ? .link
            : base.flatMap { CallLink.parse($0) } != nil ? .button : .none
        c.hasPlace = !e.location.isEmpty
        let shown = shownGuests(e)
        c.removedGuests = removedGuests(e).count
        c.addsGuest = c.canEdit && (EditorRows.hasGuests(e) || c.removedGuests > 0)
        c.guests = canEditGuests(e) ? shown.indices.filter { !shown[$0].isMe && !shown[$0].isOrganizer } : []
        c.moreGuests = shown.count < e.attendees.count
        c.guestField = panelMenus.opened == .participants && canEditGuests(e)
        c.guestsCard = panelMenus.opened == .participants && !canEditGuests(e)
        c.ruleEditable = ruleEditable(e)
        c.editOnWeb = !(c.canEdit && c.ruleEditable) && e.recurrence?.isHeld == false && e.webLink != nil
        c.hasMore = !panelMenuChoices(.more).isEmpty
        c.foot = panelFoot(e)
        return c
    }

    /// The add strip's buttons.
    func panelAdds(_ e: CalendarEvent) -> [EditorRow] { EditorRows.adds(editorContext(e)).filter { $0 != .repeats || ruleEditable(e) } }

    /// Google adds guests; Apple's calendar API does not.
    func canEditGuests(_ e: CalendarEvent) -> Bool { editorCanEdit(e) && store.canEditParticipants(calendarID: e.calendarID) }

    /// Five guests, then "7 more" (never "1 more": that line would hold the guest).
    func shownGuests(_ e: CalendarEvent) -> [Attendee] {
        panelMenus.allGuests || e.attendees.count <= 6 ? e.attendees : Array(e.attendees.prefix(5))
    }

    /// Guests taken off in a change that is not sent yet: they can be put back.
    func removedGuests(_ e: CalendarEvent) -> [Attendee] {
        (edits.unsent[e.id]?.base.attendees ?? []).filter { a in !e.attendees.contains { $0.email == a.email && $0.name == a.name } }
    }

    /// Runs a change that may take the keyboard's stop away (an add button whose row comes, a value back at its default): the keyboard
    /// goes to the new row, else to the next stop that is still there.
    func keepingStop(_ change: () -> Void) {
        guard let old = panelMenus.stop, !old.isText else { change(); return }
        let before = panelStops
        change()
        let now = panelStops
        guard panelMenus.stop == old, before.contains(old), !now.contains(old) else { return }
        let row: [PanelStop] = switch old { case .add(.call): [.link, .callButton]; case .add(.repeats): [.repeats]; default: [] }
        let rest = before.firstIndex(of: old).map { before[$0...] + before[..<$0] } ?? []
        guard let next = (row + rest).first(where: now.contains) else { panelMenus.stop = nil; return }
        focusPanelStop(next)
    }

    // MARK: Empty rows

    /// A button of the add strip: its row comes with the keyboard in it, or its menu opens.
    func addRow(_ r: EditorRow) {
        guard let e = selectedEvent else { return }
        blurTick += 1
        switch r {
        case .participants:
            if canEditGuests(e) { openRow(r, .guest) } else { panelMenus.opened = r; panelMenus.stop = .guestsCard }
        case .call:
            if canInventVideoLink { panelMenus.stop = .add(.call); openPanelMenuByKeyboard(.call) } else { startPastingLink() }
        case .location: openRow(r, .place)
        case .repeats: openRepeatMenu(byKeyboard: true)
        case .notes: openRow(r, .notes)
        default: break
        }
    }

    /// Shows an empty row and puts the keyboard in its field, once SwiftUI has made the field.
    func openRow(_ r: EditorRow, _ f: PanelFocus) {
        panelMenus.opened = r
        panelMenus.stop = f.stop
        for d in [0.02, 0.08] { after(d) { [weak self] in if self?.panelMenus.opened == r { self?.focusEditorField(f) } } }
    }

    /// A field was left: its row goes when it is empty (later, so a click on a suggestion lands first).
    func closeRow(_ f: PanelFocus) {
        if f == .guest { settleGuestQuery() }
        let row = f == .video ? .call : f.row
        if row != nil && panelMenus.opened == row { panelMenus.opened = nil }
    }

    var panelStops: [PanelStop] { selectedEvent.map { PanelTabOrder.stops(panelStopContext($0)) } ?? [] }

    /// The event panel shows an event the keyboard can move through.
    var panelTakesKeys: Bool { overlay == nil && rightColumnVisible && selectedEvent != nil && !chromeState.searchFocused }

    /// Moves the keyboard to a stop: a text field takes the keyboard, any other stop shows the focus ring.
    func focusPanelStop(_ s: PanelStop) {
        if let m = panelMenus.open, Self.keyboardMenus.contains(m) || Self.fieldPickers.contains(m) { closePanelMenu() }
        panelMenus.stop = s
        if let f = s.focus { focusEditorField(f) } else { blurTick += 1 }
        if s == .allDay { openAllDayPicker() }
    }

    /// Tab (1) and Shift-Tab (-1); also Return in a one-line field ("saves, moves on").
    func movePanelStop(_ d: Int) {
        let list = panelStops
        let current = panelMenus.stop.flatMap { list.contains($0) ? $0 : nil }
        guard let next = PanelTabOrder.step(from: current, in: list, by: d) else { return }
        focusPanelStop(next)
    }

    /// The editor's text field focus changed (`PanelDetailView`).
    func panelFieldFocusChanged(_ f: PanelFocus?) {
        if let f {
            panelMenus.stop = f.stop
            if let r = f.row { panelMenus.opened = r }
            // Tab left a field: what it has typed counts for this one's list
            let typed = panelMenus.pending
            panelMenus.pending = nil
            typed?()
            openFieldPicker(f)
            return
        }
        // left the field (Esc, a click elsewhere); a move to a switch or menu has set its stop already
        if panelMenus.stop?.isText == true { panelMenus.stop = nil }
    }

    /// Space, Return (or Down for a menu) on a stop that is not a text field, and a click on it.
    func activatePanelStop(_ s: PanelStop) {
        guard let e = selectedEvent else { return }
        switch s {
        case .allDay: if panelMenus.open == .datePicker { setSelectedAllDay(!e.isAllDay) } else { openAllDayPicker() }
        case .timeZone: openZonePicker(byKeyboard: true)
        case .repeats: openRepeatMenu(byKeyboard: true)
        case .editOnWeb: if let url = e.webLink { NSWorkspace.shared.open(url) }
        case .guestsCard: openAccountsForGuests()
        case .join: joinCall(e)
        case .add(let r): addRow(r)
        case .more: openPanelMenuByKeyboard(.more)
        case .maps: openPanelMenuByKeyboard(.maps)
        case .moreGuests: keepingStop { panelMenus.allGuests = true }
        case .callButton: keepingStop { edits.newMeet.contains(e.id) ? removeCall() : restoreCall() }
        case .restore(let i): keepingStop { restoreGuest(removedGuests(e)[i]) }
        case .save:
            // the button says "Save": a guest who is still being typed gets the question first
            if isDraftOpen { panelFoot(e) == .send ? saveDraft(notify: true) : submitDraft() } else { sendUnsent(notify: true) }
        case .saveQuiet: if isDraftOpen { saveDraft() } else { sendUnsent(notify: false) }
        case .calendar: openPanelMenuByKeyboard(.calendar)
        case .busy: openPanelMenuByKeyboard(.availability)
        case .visibility: openPanelMenuByKeyboard(.visibility)
        case .reminders: openPanelMenuByKeyboard(.reminders)
        case .going, .person: break
        default: if let f = s.focus { focusEditorField(f) }
        }
    }

    /// Option + a letter: jump to its stop. A menu stop opens its menu.
    func jumpToPanelStop(_ s: PanelStop) {
        panelMenus.jumpLetters = false
        focusPanelStop(s)
        if s.opensMenu { activatePanelStop(s) }
    }

    /// Going? Yes · Maybe · No, moved by Left and Right.
    func movePanelReply(_ d: Int) {
        guard let e = selectedEvent else { return }
        let order: [ResponseStatus] = [.confirmed, .tentative, .declined]
        let i = order.firstIndex(of: e.myReply) ?? (d > 0 ? -1 : order.count)
        let n = min(max(i + d, 0), order.count - 1)
        if order[n] != e.myReply { setMyReply(order[n]) }
    }

    /// The panel's part of `KeyRouter`: true when the key was used. `typing`: a text field has the keyboard.
    func handlePanelKey(_ k: KeyInput, typing: Bool) -> Bool {
        guard panelTakesKeys else { return false }
        typealias R = ShortcutResolver
        let bare = !k.command && !k.control && !k.option

        if k.option && !k.command && !k.control && !typing, let c = k.letter.first,
           let s = PanelTabOrder.jump(c, in: panelStops) {
            jumpToPanelStop(s)
            return true
        }
        // a field's picker (times, date): its field keeps the keyboard
        if typing, let m = panelMenus.open, Self.fieldPickers.contains(m), handleFieldPickerKey(k, menu: m) { return true }
        // the guest and place fields: Up and Down move through the suggestions (the field keeps typing)
        if typing, bare, k.keyCode == R.keyDown || k.keyCode == R.keyUp {
            let d = k.keyCode == R.keyDown ? 1 : -1
            if panelMenus.stop == .guest, moveGuestHighlight(d) { return true }
            if panelMenus.stop == .place, panelMenus.open == .places { movePanelHighlight(d, in: .places); return true }
        }
        // Down in such a field opens its picker again (after Esc or a press elsewhere closed it)
        if typing, bare, k.keyCode == R.keyDown, panelMenus.open == nil, let f = panelMenus.stop?.focus, fieldPicker(f) != nil {
            openFieldPicker(f)
            return panelMenus.open != nil
        }
        // an open menu takes the keys, also when a click opened it
        if !typing, let m = panelMenus.open, Self.keyboardMenus.contains(m) {
            switch k.keyCode {
            case R.keyDown, R.keyUp:
                movePanelHighlight(k.keyCode == R.keyDown ? 1 : -1, in: m)
                return true
            case R.keyReturn, R.keyEnter:
                pickHighlighted(m)
                return true
            case R.keyRight where m == .more:
                if panelMenuChoices(m).first(where: { $0.key == panelMenus.highlight })?.opens != nil { pickHighlighted(m) }
                return true
            case R.keyLeft where panelMenus.fromMore:
                openPanelMenuByKeyboard(.more)
                panelMenus.highlight = "more:\(m.rawValue)"
                return true
            case R.keyEscape:
                cancelPanelMenu()
                return true
            case R.keyTab:
                closePanelMenu()
            case R.keyLeft where m == .repeats, R.keyRight where m == .repeats:
                if let h = panelMenus.highlight { stepCustomRepeat(h, by: k.keyCode == R.keyRight ? 1 : -1) }
                return true
            case R.keyDelete where m == .timeZone:
                if !panelMenus.zoneQuery.isEmpty { zoneQueryChanged(String(panelMenus.zoneQuery.dropLast())) }
                return true
            default:
                // the time zone list: typing searches it (Space too: "New York")
                if m == .timeZone, !k.command && !k.control && !k.option, !k.characters.isEmpty,
                   k.characters.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && $0.value < 0xF700 }) {
                    zoneQueryChanged(panelMenus.zoneQuery + k.characters)
                    return true
                }
                if bare && k.characters == " " { pickHighlighted(m); return true }
                return bare
            }
        }
        // the date's menu with the All day switch in it: arrows, Return and Esc are the calendar's, Space flips the switch
        if !typing, panelMenus.stop == .allDay, panelMenus.open == .datePicker, handleFieldPickerKey(k, menu: .datePicker) { return true }

        guard let stop = panelMenus.stop else { return false }
        if typing != stop.isText {
            // the keyboard is somewhere else (a click left the stop behind)
            if !typing { panelMenus.stop = nil }
            return false
        }

        if k.keyCode == R.keyTab && !k.command && !k.control && !k.option {
            movePanelStop(k.shift ? -1 : 1)
            return true
        }
        if typing { return false }

        switch k.keyCode {
        case R.keyEscape:
            panelMenus.stop = nil
            return true
        case R.keyReturn, R.keyEnter:
            guard bare else { return false }
            activatePanelStop(stop)
            return true
        case R.keyDown, R.keyUp:
            guard bare, stop.opensMenu else { return false }
            activatePanelStop(stop)
            return true
        case R.keyLeft, R.keyRight:
            guard bare, stop == .going else { return false }
            movePanelReply(k.keyCode == R.keyRight ? 1 : -1)
            return true
        case R.keyDelete, R.keyForwardDelete:
            guard case .person(let i) = stop, let a = selectedEvent.map(shownGuests), a.indices.contains(i) else { return false }
            keepingStop { removeSelectedGuest(email: a[i].email, name: a[i].name) }
            return true
        default:
            if bare && k.characters == " " { activatePanelStop(stop); return true }
            return false
        }
    }

    func pickHighlighted(_ m: PanelMenu) {
        if let c = panelMenuChoices(m).first(where: { $0.key == panelMenus.highlight }) { pick(c) }
    }
}
