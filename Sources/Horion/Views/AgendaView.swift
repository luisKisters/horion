import SwiftUI
import HorionKit

/// The column at rest: what runs now (the only card, with Join), what comes next, the rest of today and tomorrow.
struct AgendaView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let t = model.panelState.today
        VStack(alignment: .leading, spacing: Space.m) {
            ColumnNotices()
            if t.live != nil || !t.alsoLive.isEmpty {
                section("Now") {
                    if let live = t.live { AgendaCard(event: live, live: true) }
                    ForEach(t.alsoLive) { AgendaRow(event: $0) }
                }
            }
            if let next = t.next {
                let minutes = Countdown.minutes(from: model.now, to: next.start)
                section("Next", note: "in \(MenuBarMenu.span(minutes))") {
                    // Close to its start a call is one click away; before that the row is enough.
                    if minutes <= Self.joinAhead && CallLink.parse(next) != nil { AgendaCard(event: next, live: false) } else { AgendaRow(event: next) }
                }
            }
            if !t.later.isEmpty { section("Later") { ForEach(t.later) { AgendaRow(event: $0) } } }
            if t.live == nil && t.alsoLive.isEmpty && t.next == nil && t.later.isEmpty && model.authState == .authorized && !model.services.google.accounts.contains(where: \.gotNothing) {
                Text("Nothing else today").font(.text).tracking(TypeTrack.text).foregroundStyle(Theme.fg3)
                    .padding(.horizontal, ColumnDim.content).padding(.top, Space.xs)
            }
            if !t.tomorrow.isEmpty { section("Tomorrow") { ForEach(t.tomorrow) { AgendaRow(event: $0) } } }
        }
        .padding(.top, Space.xs).padding(.bottom, Space.l)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// Minutes before the start from which Next shows its Join button.
    static let joinAhead = 15

    private func section<C: View>(_ title: String, note: String? = nil, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) { ColumnLabel(text: title, note: note); content() }
    }
}

/// The event that runs now, or the next one with a call shortly before it starts: title, time left, Join.
struct AgendaCard: View {
    @Environment(AppModel.self) private var model
    let event: CalendarEvent
    let live: Bool
    @State private var hover = false

    var body: some View {
        let call = CallLink.parse(event)
        VStack(alignment: .leading, spacing: Space.m) {
            Button { model.panelOpen(event) } label: {
                HStack(alignment: .firstTextBaseline, spacing: ColumnDim.gap) {
                    AgendaDot(event: event)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.title.isEmpty ? "(No title)" : event.title).font(.textMedium).tracking(TypeTrack.text).foregroundStyle(Theme.fg).lineLimit(2)
                        HStack(spacing: 6) {
                            Text(model.fmt.timeRange(event.start, event.end)).foregroundStyle(Theme.fg2)
                            if live { Text("\(MenuBarMenu.span(Countdown.minutes(from: model.now, to: event.end))) left").foregroundStyle(Theme.live) }
                        }
                        .font(.smallTab).tracking(TypeTrack.small).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let call { JoinCallButton(event: event, call: call) }
        }
        .padding(Space.m)
        .background(RoundedRectangle(cornerRadius: Radius.control).fill(hover ? Theme.hoverPop : Theme.raised))
        .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Theme.raisedEdge, lineWidth: 0.5))
        .shade(.raised)
        .onHover { hover = $0 }
        .animation(Motion.fast, value: hover)
        .padding(.horizontal, ColumnDim.pad)
    }
}

/// The filled Join over the card's whole width, with its ⌘J hint.
struct JoinCallButton: View {
    @Environment(AppModel.self) private var model
    let event: CalendarEvent
    let call: CallLink
    @State private var hover = false

    var body: some View {
        Button { model.joinCall(event) } label: { JoinFillLabel(call: call, hot: hover) }
            .buttonStyle(PressStyle(scale: 0.98))
            .onHover { hover = $0 }
            .animation(Motion.fast, value: hover)
            .help("Join \(call.name)  \u{2318}J")
    }
}

/// The calendar's colour as an 8 pt dot.
struct AgendaDot: View {
    @Environment(AppModel.self) private var model
    let event: CalendarEvent
    var body: some View { Circle().fill(Theme.calendarMark(model.hexColor(of: event))).frame(width: Dim.dot, height: Dim.dot) }
}

/// One event in the agenda or the search results: start time, dot, title. Opens the event.
struct AgendaRow: View {
    @Environment(AppModel.self) private var model
    let event: CalendarEvent
    /// The search text: where it occurs, the title is bold.
    var match: String?
    /// The keyboard's row in the search results.
    var current = false
    var action: (() -> Void)?
    @State private var hover = false

    var body: some View {
        let declined = event.myReply == .declined
        Button { if let action { action() } else { model.panelOpen(event) } } label: {
            HStack(spacing: ColumnDim.gap) {
                // it began on another day and still runs: that day
                let since = match == nil && event.start < model.math.startOfDay(model.now) && event.end > model.now
                Text(event.isAllDay ? "all day" : since ? model.fmt.weekdayShort(event.start) : model.fmt.time(event.start)).font(.smallTab).tracking(TypeTrack.small).foregroundStyle(Theme.fg2)
                    .lineLimit(1).frame(width: ColumnDim.timeColumn, alignment: .leading)
                AgendaDot(event: event)
                Self.title(event.title.isEmpty ? "(No title)" : event.title, match: match).tracking(TypeTrack.text)
                    .foregroundStyle(declined ? Theme.fg3 : Theme.fg).strikethrough(declined, color: Theme.fg3).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if CallLink.parse(event) != nil { SFIcon(name: "video", size: 10.5, color: Theme.fg3) }
            }
            .padding(.horizontal, Space.s).frame(height: Dim.row)
            .background(RoundedRectangle(cornerRadius: Radius.row).fill(current ? Theme.chip : hover ? Theme.hoverRail : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(RightClickMenu { _ in model.eventMenu(event) })
        .onHover { hover = $0 }
        .animation(Motion.fast, value: hover)
        .padding(.horizontal, ColumnDim.pad)
    }

    /// The title with every occurrence of `match` (case and accents ignored) in 600.
    static func title(_ t: String, match: String?) -> Text {
        let q = (match ?? "").trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return Text(t).font(.text) }
        var out = Text(verbatim: "")
        var rest = t[...]
        while let r = rest.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) {
            out = out + Text(verbatim: String(rest[..<r.lowerBound])).font(.text) + Text(verbatim: String(rest[r])).font(.textSemibold)
            rest = rest[r.upperBound...]
        }
        return out + Text(verbatim: String(rest)).font(.text)
    }
}
