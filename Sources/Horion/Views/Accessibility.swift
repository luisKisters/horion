import SwiftUI
import HorionKit

// Names for VoiceOver and for the checks in scripts/ui, which find every target by its name.

extension View {
    /// The tooltip of an icon button, and its name. The key after two spaces ("Close  esc") is not part of the name.
    func named(_ tip: String, tooltip: Bool = true) -> some View {
        help(tooltip ? tip : "").accessibilityLabel(tip.components(separatedBy: "  ")[0])
    }

    /// Gives every event drawn in a canvas an element of its own, at its place in the canvas. `id`: of the drawn block; an event over
    /// midnight has two.
    func eventElements(_ events: [(id: String, event: CalendarEvent, rect: CGRect)], fmt: Fmt, selected: String?, draft: String?, open: @escaping (String) -> Void) -> some View {
        elements(events.map { ($0.id, $0.rect, $0.event) }) { EventElement(event: $0, fmt: fmt, selected: $0.id == selected, isNew: $0.id == draft, open: open) }
    }

    /// The same for a week of the month view: its events, its days and its "n more".
    func monthElements(_ items: [MonthItem], fmt: Fmt, selected: String?, draft: String?, open: @escaping (MonthItem) -> Void) -> some View {
        elements(items.map { ("\($0.kind)|\($0.day.timeIntervalSince1970)|\($0.event?.id ?? "")", $0.rect, $0) }) { it in
            if let e = it.event { EventElement(event: e, fmt: fmt, selected: e.id == selected, isNew: e.id == draft) { _ in open(it) } }
            else { Button((it.kind == .more ? it.text + ", " : "") + fmt.inspectorDate(it.day)) { open(it) } }
        }
    }

    private func elements<T>(_ list: [(id: String, rect: CGRect, item: T)], @ViewBuilder element: @escaping (T) -> some View) -> some View {
        accessibilityElement(children: .contain).accessibilityChildren {
            ZStack(alignment: .topLeading) {
                ForEach(list, id: \.id) { e in
                    element(e.item).frame(width: e.rect.width, height: e.rect.height).offset(x: e.rect.minX, y: e.rect.minY)
                }
            }
        }
    }

    /// The same for a picture of one event.
    func eventElement(_ e: CalendarEvent, fmt: Fmt, selected: String?, draft: String?, open: @escaping (String) -> Void) -> some View {
        accessibilityRepresentation { EventElement(event: e, fmt: fmt, selected: e.id == selected, isNew: e.id == draft, open: open) }
    }
}

private struct EventElement: View {
    let event: CalendarEvent
    let fmt: Fmt
    let selected: Bool
    /// Not saved yet.
    let isNew: Bool
    let open: (String) -> Void
    var body: some View {
        Button(event.spokenName(fmt, isNew: isNew)) { open(event.id) }.accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension CalendarEvent {
    /// "Office hours, Thu Oct 1, 17:00–18:00"; an all-day event has no time.
    func spokenName(_ fmt: Fmt, isNew: Bool) -> String {
        "\(title.isEmpty ? (isNew ? "New event" : "(No title)") : title), \(fmt.inspectorDate(start))" + (isAllDay ? ", all day" : ", \(fmt.timeRange(start, end))")
    }
}
