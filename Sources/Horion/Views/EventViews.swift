import SwiftUI
import HorionKit

/// Diagonal stripes (135 degrees): teammate overlay fills.
struct Stripes: View {
    var color: Color
    var on: CGFloat = 2
    var off: CGFloat = 2
    var body: some View {
        Canvas { ctx, size in
            let period = on + off
            var x = -size.height
            var path = Path()
            while x < size.width + size.height {
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += period * 1.4142
            }
            ctx.stroke(path, with: .color(color), lineWidth: on * 1.4142)
        }
    }
}

/// My reply as the grid draws it (the organizer and an event without guests count as accepted.
enum EventReply: Equatable {
    case accepted, maybe, notAnswered, declined
    init(_ e: CalendarEvent) {
        switch e.myReply {
        case .confirmed: self = .accepted
        case .tentative: self = .maybe
        case .declined: self = .declined
        case .needsAction: self = .notAnswered
        }
    }
    /// The word the "+N" stack shows after the title.
    var label: String? {
        switch self {
        case .accepted: nil
        case .maybe: "maybe"
        case .notAnswered: "no reply"
        case .declined: "declined"
        }
    }
}

/// The colours of one block in one state. Declined and not answered have no fill of their own (the sheet shows).
struct BlockColors: Equatable {
    var fill: RGB
    /// The hatch bands of a maybe block (drawn over `fill`).
    var stripe: RGB?
    var title: RGB
    var time: RGB
    /// 1 pt inside the edge.
    var outline: RGB?
    var strike = false
}

extension EventPalette {
    func colors(reply: EventReply, past isPast: Bool, dark: Bool) -> BlockColors {
        let ink = InkRGB.of(dark)
        switch reply {
        case .accepted, .maybe:
            if isPast { return BlockColors(fill: past, title: pastTitle, time: pastTime) }
            return BlockColors(fill: fill, stripe: reply == .maybe ? hatch : nil, title: title, time: time)
        case .notAnswered:
            // Hollow, with the solid colour as its edge: it waits for an answer.
            return BlockColors(fill: ink.sheet, title: isPast ? ink.fg2 : ink.fg, time: ink.fg2, outline: isPast ? edge : solid)
        case .declined:
            return BlockColors(fill: ink.sheet, title: ink.fg3, time: ink.fg3, outline: edge, strike: true)
        }
    }
}

struct EventStyle: Equatable {
    var palette: EventPalette
    var past: Bool
    var selected: Bool
    /// Laid against or over another block: a 1.5 pt cut in the sheet colour around it.
    var over: Bool
    var hovered = false
    /// The event being created: dashed ring over `actWash`.
    var draft = false
    var isDark = true
    var reply: EventReply = .accepted
    /// 15 minutes or less: shows only its start time.
    var isShort = false
    /// Changes the editor holds that are not sent yet: a small dot in the top-right corner (the editor's "not sent" dot).
    var unsent = false

    init(palette: EventPalette, past: Bool, selected: Bool, overlapping: Bool) {
        self.palette = palette; self.past = past; self.selected = selected; self.over = overlapping
    }

    var colors: BlockColors {
        var c = palette.colors(reply: reply, past: past, dark: isDark)
        if selected && !draft {
            c = BlockColors(fill: palette.solid, title: palette.onSolid, time: palette.onSolid, strike: c.strike)
        } else if hovered && !past {
            if c.outline == nil { c.fill = palette.hover } else { c.fill = palette.past }
        }
        return c
    }
}

/// Teammate busy block (`.mate`): striped in the teammate's colour on the right of the column.
struct TeammateCell: View, Equatable {
    let size: CGSize
    let hue: Color
    var body: some View {
        ZStack {
            Theme.sheet.opacity(0.6)
            Stripes(color: hue.opacity(0.24), on: 2, off: 4)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: Radius.event))
        .overlay(RoundedRectangle(cornerRadius: Radius.event).strokeBorder(hue, lineWidth: 1))
    }
}
