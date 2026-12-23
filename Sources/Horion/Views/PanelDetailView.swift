import SwiftUI
import AppKit
import HorionKit

/// The event in the right column: title, time, then only the rows that hold a value (`EditorRows`), and under them one strip of add
/// buttons for what is missing. Rare options are in the "…" menu. Icons share one line (16 pt in), texts one (44), and everything
/// ends 16 before the edge; fields and hover fills bleed 8 past the text.
/// While the new event is the selected event the title has the keyboard and the foot (`PanelFoot`) has Save.
struct PanelDetailView: View {
    @Environment(AppModel.self) private var model
    /// This panel's own event, also while it fades out and another one is open already.
    let e: CalendarEvent
    @FocusState private var focus: PanelFocus?
    /// While it fades out, its fields must not write into the event that is open now.
    private var isOpen: Bool { model.selectedEventID == e.id }

    var body: some View {
        let canEdit = model.editorCanEdit(e)
        let adds = model.panelAdds(e)
        let rows = EditorRows.shown(model.editorContext(e))
        let strip = adds.filter { !rows.contains($0) }
        VStack(alignment: .leading, spacing: PanelMetrics.rowGap) {
            top(canEdit: canEdit, rows: rows)
            if let r = model.titleOffer { offer(r) }
            ForEach(rows.filter { $0 != .title }, id: \.self) { r in
                if adds.contains(r) { PanelEmptyRow(row: r) } else { row(r, canEdit: canEdit) }
            }
            if !strip.isEmpty { PanelAddStrip(adds: strip) }
        }
        .padding(.top, 8).padding(.horizontal, PanelMetrics.inset).padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .onAppear { if model.titleFocusPending { focus = .title } }
        .onChange(of: model.focusTitleTick) { _, _ in if model.titleFocusPending { focus = .title } }
        // Esc itself is KeyRouter's: it leaves the field and peels one layer (`KeyStates`).
        .onChange(of: model.blurTick) { _, _ in focus = nil }
        .onChange(of: model.panelMenus.focusTick) { _, _ in focus = model.panelMenus.focusRequest }
        .onChange(of: focus) { old, new in
            model.panelFieldFocusChanged(new)
            guard let old, old != new else { return }
            // a field's menu and its empty row close with it (later, so a click on one of the menu's rows lands first)
            after(0.15) {
                guard focus != old else { return }
                model.closeFieldPicker(old)
                if let m = model.panelMenus.open, m == (old == .place ? .places : old == .guest ? .guests : nil) { model.closePanelMenu() }
                model.closeRow(old)
            }
        }
        .background(ResignFocusOnInsert(skip: { model.titleFocusPending || model.panelMenus.opened != nil }))
    }

    // MARK: Title

    private func top(canEdit: Bool, rows: [EditorRow]) -> some View {
        HStack(alignment: .top, spacing: PanelMetrics.gap) {
            dot(menu: !rows.contains(.calendar))
            Group {
                if canEdit {
                    TextField("", text: Binding(get: { (model.event(id: e.id) ?? e).title }, set: { if isOpen { model.setSelectedTitle($0) } }), prompt: nil, axis: .vertical)
                        .textFieldStyle(.plain)
                        .lineLimit(1...5)
                        .accessibilityLabel("Title")
                        .panelPlaceholder(model.isDraftOpen ? "New event" : "(No title)", when: e.title.isEmpty, font: .title15)
                        .focused($focus, equals: .title)
                        .onSubmit { submit() }
                        .editorField(focused: focus == .title, editable: true)
                        .panelStop(.title)
                } else {
                    Text(e.title.isEmpty ? "(No title)" : e.title).lineLimit(5).truncationMode(.tail).help(e.title).offset(y: -1)     // where the field draws it
                }
            }
            .font(.title15).tracking(TypeTrack.title).foregroundStyle(Theme.fg)
            .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
            .padding(.vertical, (PanelMetrics.row - 20) / 2)      // the first line is level with the dot and the buttons
            HStack(spacing: 2) {
                if let why = model.lockedReason(e) { PanelIcon(name: .lock).padding(.trailing, Space.xs).help(why).accessibilityElement().accessibilityLabel(why) }
                if !model.panelMenuChoices(.more).isEmpty {
                    IconButton(icon: .more, name: "More") { model.openPanelMenu(.more) }
                        .panelStop(.more, radius: Radius.small, inset: 0)
                        .panelMenuAnchor(.more)
                }
                IconButton(icon: .x, name: "Close  esc") { model.closePanel() }
            }
            .frame(height: PanelMetrics.row)
            .padding(.trailing, PanelMetrics.iconBleed)
        }
    }

    /// The day and time read from the title ("Tue 5 Nov, 13:00–14:00"): Return or a click takes it, Esc or typing on leaves the title.
    private func offer(_ r: TitleReading) -> some View {
        let text = PanelText.offer(model.offered(r, e), repeats: r.when.repeats != nil, model.fmt)
        return Button { model.takeTitleOffer() } label: {
            HStack(spacing: 8) {
                Text(text).font(.smallTab).foregroundStyle(Theme.fg2).lineLimit(2).multilineTextAlignment(.leading)
                Keycap(text: "\u{21A9}")
            }
            .frame(minHeight: 20).contentShape(Rectangle())
            .editorField(focused: false, editable: true)
        }
        .buttonStyle(.plain).accessibilityLabel("Set to \(text)")
        .padding(.leading, PanelMetrics.icon + PanelMetrics.gap)
    }

    private var calendarName: String { model.calendarInfo(e.calendarID)?.title ?? "Calendar" }

    private var colorDot: some View { Circle().fill(Theme.calendarMark(model.hexColor(of: e))).frame(width: Dim.dot, height: Dim.dot) }

    /// The event's colour; a click opens the calendar menu. `menu`: it is the menu's own control, there is no calendar row.
    @ViewBuilder
    private func dot(menu: Bool) -> some View {
        let button = Button { model.openPanelMenu(.calendar) } label: {
            colorDot.frame(width: PanelMetrics.icon, height: PanelMetrics.row).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!model.isWritable(e))
        .help(calendarName).accessibilityLabel("Calendar: \(calendarName)")
        if menu { button.panelStop(.calendar, radius: Radius.small, inset: 2).panelMenuAnchor(.calendar) } else { button }
    }

    /// Where a new event goes: the calendar's dot and name.
    private var calendarRow: some View {
        EditorRowBox { colorDot } content: { PanelValueRow(text: calendarName, menu: .calendar, stop: .calendar) }
            .accessibilityLabel("Calendar: \(calendarName)")
    }

    // MARK: Rows

    @ViewBuilder
    private func row(_ r: EditorRow, canEdit: Bool) -> some View {
        switch r {
        case .title: EmptyView()
        case .calendar: calendarRow
        case .when: EditorRowBox(icon: .clock) { when(canEdit: canEdit) }
        case .going: EditorRowBox(icon: .reply) { PanelGoingRow(e: e) }
        case .call: EditorRowBox(icon: .video) { PanelCallRow(e: e, canEdit: canEdit, focus: $focus) }
        case .location: EditorRowBox(icon: .pin) { PanelLocationRow(e: e, canEdit: canEdit, focus: $focus) }
        case .participants: EditorRowBox(icon: .users) { PanelParticipants(e: e, canEdit: canEdit, focus: $focus) }
        case .repeats: EditorRowBox(icon: .repeats) { repeats(canEdit: canEdit && model.ruleEditable(e)) }
        case .notes: EditorRowBox(icon: .notes) { notes(canEdit: canEdit) }
        case .reminders: EditorRowBox(icon: .bell) { PanelValueRow(text: Reminders.text(e.reminders), menu: .reminders, stop: .reminders, enabled: model.isWritable(e)) }
        case .availability: EditorRowBox(icon: .calendar) { PanelValueRow(text: PanelText.availability(e.availability), menu: .availability, stop: .busy, enabled: model.isWritable(e)) }
        case .visibility: EditorRowBox(icon: .lock) { PanelValueRow(text: PanelText.visibility(e.visibility), menu: .visibility, stop: .visibility, enabled: model.isWritable(e)) }
        }
    }

    /// Date, start – end, length; first and last day of an all-day event. The length (or "All day") opens the date's menu, which has the All day switch.
    private func when(canEdit: Bool) -> some View {
        let days = e.isAllDay ? model.math.daysBetween(e.start, e.end) : 1
        // A 12-hour clock's times do not fit beside the date: they get a line of their own.
        let two = !model.use24h && !e.isAllDay
        let lines = two ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s)) : AnyLayout(HStackLayout(spacing: 0))
        return lines {
            PanelCommitField(name: e.isAllDay ? "First day" : "Date", value: PanelText.day(e.start, model.fmt), editable: canEdit, focusKey: .date, focus: $focus,
                             commit: { model.setSelectedDay($0) }, onReturn: submit,
                             onType: { model.fieldPickerTyped(.date, $0) }, resync: model.panelMenus.pickTick)
                .panelStop(.date)
                .panelMenuAnchor(.datePicker)
            HStack(spacing: 0) {
                if e.isAllDay && (canEdit || days > 1) {
                    Text("\u{2013}").foregroundStyle(Theme.fg3).padding(.trailing, 7)      // the first field ends 7 pt after its text
                    PanelCommitField(name: "Last day", value: PanelText.day(model.lastDay(e).day, model.fmt), editable: canEdit, focusKey: .end, focus: $focus,
                                     commit: { model.setSelectedLastDay($0) }, onReturn: submit,
                                     onType: { model.fieldPickerTyped(.end, $0) }, resync: model.panelMenus.pickTick)
                        .panelStop(.end)
                        .panelMenuAnchor(.lastDay)
                }
                if !e.isAllDay {
                    time(e.start, .start, .startTime, canEdit: canEdit) { model.setSelectedStart($0); return true }.padding(.leading, two ? -Space.s : 2)
                    Text("\u{2013}").foregroundStyle(Theme.fg3).offset(x: canEdit ? 2 : 0)     // a field draws its text 2 to the right
                    time(e.end, .end, .endTime, canEdit: canEdit) { model.setSelectedEnd($0) }
                }
                let length = Text(e.isAllDay ? (days > 1 ? "\(days) days" : "All day") : PanelText.editorDuration(e.durationMinutes))
                    .font(.smallTab).foregroundStyle(Theme.fg3).lineLimit(1).fixedSize()
                if canEdit {
                    Button { model.panelMenus.stop = .allDay; model.openAllDayPicker() } label: {
                        length.frame(height: 20).contentShape(Rectangle())
                            .editorField(focused: false, editable: true, held: model.panelMenus.open == .datePicker && model.panelMenus.stop == .allDay)
                    }
                    .buttonStyle(.plain).help("All day").padding(.leading, 6)
                } else {
                    length.padding(.leading, 6)
                }
            }
            .frame(height: 20)
        }
        .fixedSize()
        .frame(height: two ? 40 + Space.s : 20)
    }

    private func time(_ d: Date, _ f: PanelFocus, _ menu: PanelMenu, canEdit: Bool, set: @escaping (Int) -> Bool) -> some View {
        PanelCommitField(name: f == .start ? "Start time" : "End time", value: model.fmt.time(d), centered: true, tabular: true, editable: canEdit, focusKey: f, focus: $focus,
                         commit: { TimeParser.parse($0).map(set) ?? false }, onReturn: submit,
                         onType: { model.fieldPickerTyped(f, $0) }, resync: model.panelMenus.pickTick)
            .panelStop(f.stop)
            .panelMenuAnchor(menu)
    }

    /// The rule ("Every week on Sun"); a click (or Return on its stop) opens the Repeat menu. A rule Horion cannot hold all of is
    /// read-only and changed on the calendar's website.
    private func repeats(canEdit: Bool) -> some View {
        let text = model.repeatText(e) ?? "Does not repeat"
        return HStack(spacing: 12) {
            if canEdit {
                PanelValueRow(text: text, menu: .repeats, stop: .repeats) { model.openRepeatMenu() }
            } else {
                Text(text).foregroundStyle(Theme.fg).lineLimit(1)
                if e.recurrence?.isHeld == false, let url = e.webLink {
                    Button("Edit in Google Calendar") { NSWorkspace.shared.open(url) }.buttonStyle(.plain).font(.small).foregroundStyle(Theme.fg2)
                        .panelStop(.editOnWeb)
                }
                Spacer(minLength: 0)
            }
        }
        .task(id: e.id) { model.store.loadRecurrence(e) }
    }

    /// The notes (Return adds a line), 18.75 pt lines: a text until clicked, then a field. Google's Meet block is not shown.
    private func notes(canEdit: Bool) -> some View {
        let v = MeetNotes.visible(e.notes)
        let editing = focus == .notes
        return ZStack(alignment: .topLeading) {
            // One field, always in the hierarchy; only its visibility follows the focus. Swapping a placeholder field for the real
            // one on focus (as this did) sent Tab into a loop: the focused field left the hierarchy, focus fell back, the
            // placeholder came back and took it again, and SwiftUI never finished the update (the app hung).
            TextField("", text: Binding(get: { MeetNotes.visible((model.event(id: e.id) ?? e).notes).text }, set: { if isOpen { model.setSelectedNotes($0) } }), axis: .vertical)
                .textFieldStyle(.plain).font(.text).foregroundStyle(Theme.fg).lineLimit(1...14).accessibilityLabel("Notes")
                .focused($focus, equals: .notes).disabled(!canEdit)
                .panelPlaceholder(EditorRow.notes.placeholder!, when: editing && v.text.isEmpty)
                .opacity(editing ? 1 : 0)
                .allowsHitTesting(editing)
            if !editing {
                Text(v.text.isEmpty ? AttributedString(EditorRow.notes.placeholder!) : Self.linked(v.text)).font(.text).foregroundStyle(v.text.isEmpty ? Theme.fg3 : Theme.fg)
                    .lineSpacing(3.75).fixedSize(horizontal: false, vertical: true)
                    .contentShape(Rectangle())
                    .onTapGesture { if canEdit { focus = .notes } }
                    .environment(\.openURL, OpenURLAction { model.openLink($0); return .handled })
            }
        }
        .padding(.vertical, 2)      // the first line's middle is the icon's
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .editorField(focused: editing, editable: canEdit)
        .panelStop(.notes)
    }

    /// The notes with their web and mail addresses as links.
    private static func linked(_ text: String) -> AttributedString {
        var out = AttributedString(text)
        for l in NotesText.links(text) {
            guard let r = Range(l.range, in: out) else { continue }
            out[r].link = l.url; out[r].foregroundColor = Theme.fg; out[r].underlineStyle = .single
        }
        return out
    }

    /// Return in a single-line field: saves the new event, or saves the field and moves on to the next stop (mockup-v20).
    private func submit() {
        model.returnInField()
    }
}
