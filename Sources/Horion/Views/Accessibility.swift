import SwiftUI
import HorionKit

// Names for VoiceOver and for the checks in scripts/ui, which find every target by its name.

extension View {
    /// The tooltip of an icon button, and its name. The key after two spaces ("Close  esc") is not part of the name.
    func named(_ tip: String) -> some View {
        help(tip).accessibilityLabel(tip.components(separatedBy: "  ")[0])
    }

    /// Gives every event drawn in a canvas an element of its own, at its place in the canvas. `id`: of the drawn block; an event over
    /// midnight has two.
    func eventElements(_ events: [(id: String, event: CalendarEvent, rect: CGRect)], fmt: Fmt, selected: String?, open: @escaping (String) -> Void) -> some View {
        accessibilityElement(children: .contain).accessibilityChildren {
            ZStack(alignment: .topLeading) {
                ForEach(events, id: \.id) { e in
                    EventElement(event: e.event, fmt: fmt, selected: e.event.id == selected, open: open)
                        .frame(width: e.rect.width, height: e.rect.height)
                        .offset(x: e.rect.minX, y: e.rect.minY)
                }
            }
        }
    }

    /// The same for a picture of one event.
    func eventElement(_ e: CalendarEvent, fmt: Fmt, selected: String?, open: @escaping (String) -> Void) -> some View {
        accessibilityRepresentation { EventElement(event: e, fmt: fmt, selected: e.id == selected, open: open) }
    }
}

private struct EventElement: View {
    let event: CalendarEvent
    let fmt: Fmt
    let selected: Bool
    let open: (String) -> Void
    var body: some View {
        Button(event.spokenName(fmt)) { open(event.id) }.accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension CalendarEvent {
    /// "Office hours, Thu Oct 1, 17:00–18:00"; an all-day event has no time.
    func spokenName(_ fmt: Fmt) -> String {
        "\(title.isEmpty ? "New event" : title), \(fmt.inspectorDate(start))" + (isAllDay ? ", all day" : ", \(fmt.timeRange(start, end))")
    }
}
