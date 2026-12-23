import SwiftUI
import AppKit

// The shared controls (design/design-system/components.md): icon buttons, key hints, buttons, the segmented control.

struct SFIcon: View {
    let name: String
    var size: CGFloat = 16
    var color: Color = Theme.fg2
    var weight: Font.Weight = .regular
    var body: some View {
        Image(systemName: name).font(.system(size: size, weight: weight)).foregroundStyle(color)
    }
}

/// Hover is a neutral wash, press is a 0.94 scale; both 120 ms.
struct PressStyle: ButtonStyle {
    var scale: CGFloat = 0.94
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(Motion.fast, value: configuration.isPressed)
    }
}

/// An icon button: 28 pt square with a 16 pt glyph, or 22 with 14 (`small`, inside a row); hover is the fill of its surface.
/// An SF Symbol at point size p is about 1.33 p tall, so the icon box of g points uses a symbol of 0.75 g.
struct IconButton: View {
    let name: String
    var small = false
    var color: Color = Theme.fg2
    var help: String?
    let action: () -> Void
    @State private var hover = false
    @Environment(\.hoverWash) private var wash
    var body: some View {
        let glyph = small ? Dim.iconGlyphSmall : Dim.iconGlyph, box = small ? Dim.iconButtonSmall : Dim.iconButton
        Button(action: action) {
            SFIcon(name: name, size: glyph * 0.75, color: hover ? Theme.fg : color)
                .frame(width: glyph, height: glyph)
                .frame(width: box, height: box)
                .background(RoundedRectangle(cornerRadius: Radius.small).fill(hover ? wash : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .animation(Motion.fast, value: hover)
        .help(help ?? "")
    }
}

/// The same icon button with one of the app's own stroke icons. `on` holds the hover look.
struct ChromeIconButton: View {
    let icon: ChromeIcon.Name
    var small = false
    var on = false
    var rail = false
    var help: String = ""
    let action: () -> Void
    @State private var hover = false
    @Environment(\.hoverWash) private var wash
    var body: some View {
        let hot = hover || on
        let glyph = small ? Dim.iconGlyphSmall : Dim.iconGlyph, box = small ? Dim.iconButtonSmall : Dim.iconButton
        Button(action: action) {
            ChromeIcon(name: icon, size: glyph, color: hot ? Theme.fg : Theme.fg2)
                .frame(width: box, height: box)
                .background(RoundedRectangle(cornerRadius: Radius.small).fill(hot ? (rail ? Theme.hoverRail : wash) : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .animation(Motion.fast, value: hot)
        .help(help)
    }
}

/// One keycap: 16 pt high, at least 16 wide, the key in 11 / 400 on a quiet fill, no edge. On a primary or danger button the fill is
/// a tint of the label. One cap holds a whole shortcut ("⌘Z"); alternatives ("↑", "↓") are separate caps.
struct Keycap: View {
    let text: String
    var onAct = false
    /// The label colour of the filled button the cap sits on (Primary: onAct, Danger: onDanger).
    var ink: Color = Theme.onKey
    var body: some View {
        HStack(spacing: 1) {
            // Geist draws ↩ as a thin squiggle: the SF Symbol, at the cap's text size, reads as the Return key.
            ForEach(Array(Self.parts(text).enumerated()), id: \.offset) { _, p in
                if p == "\u{21A9}" { Image(systemName: "return").font(.system(size: TypeSize.small - 1, weight: .semibold)) }
                else { Text(p).font(.smallTab) }
            }
        }
        .foregroundStyle(onAct ? ink.opacity(0.75) : Theme.fg3)
        .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16, maxHeight: 16)
        .background(RoundedRectangle(cornerRadius: Radius.mark).fill(onAct ? ink.opacity(0.1) : Theme.track))
        .fixedSize()
    }
    /// The return glyph is drawn as a symbol, so a shortcut is split around it ("⌘↩" → "⌘", "↩").
    static func parts(_ s: String) -> [String] {
        var out: [String] = [], run = ""
        for ch in s { if ch == "\u{21A9}" { if !run.isEmpty { out.append(run); run = "" }; out.append("\u{21A9}") } else { run.append(ch) } }
        if !run.isEmpty { out.append(run) }
        return out
    }
}

/// One shortcut in one cap: the keys of a combination are joined ("⌘", "Z" → "⌘Z"). "or" splits alternatives.
struct Keycaps: View {
    let keys: [String]
    var onAct = false
    var ink: Color = Theme.onKey
    /// Between alternatives (and around "or").
    var spacing: CGFloat = 3
    var body: some View {
        HStack(spacing: spacing) {
            ForEach(Array(Self.groups(keys).enumerated()), id: \.offset) { i, g in
                if i > 0 { Text("or").font(.small).foregroundStyle(Theme.fg3) }
                Keycap(text: g, onAct: onAct, ink: ink)
            }
        }
    }
    static func glyph(_ k: String) -> String { k == "command" ? "\u{2318}" : k }
    static func groups(_ keys: [String]) -> [String] {
        keys.split(separator: "or").map { $0.map(glyph).joined() }
    }
}

/// The kinds of button. All are 28 high (32 over the full width), radius 8:
/// - primary: the key finish (`KeyFace`), one per place: Save, Join, Send.
/// - secondary: a neutral fill one step above the surface it sits on, no edge in Dark, a 0.5 pt edge in Light.
/// - ghost: text only; on hover the surface's hover fill. Icon buttons are ghosts too.
/// - danger: the red fill, only to confirm a delete.
enum ButtonKind: Sendable { case primary, secondary, ghost, danger }

/// The primary button's face: nearly white in Dark, charcoal in Light, lit from above, with an edge that darkens toward the bottom.
struct KeyFace: View {
    var hot = false
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let t = InkRGB.of(scheme == .dark)
        let shape = RoundedRectangle(cornerRadius: Radius.control)
        shape.fill(LinearGradient(colors: hot ? [t.keyHover.color] : [t.keyTop.color, t.keyBottom.color], startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(LinearGradient(colors: [t.keyEdgeTop.color, t.keyEdgeBottom.color], startPoint: .center, endPoint: .bottom), lineWidth: 1))
            .shadow(color: .black.opacity(0.10), radius: 1, y: 1)
    }
}

struct ButtonFace: ViewModifier {
    let kind: ButtonKind
    var hot = false
    var disabled = false
    var fullWidth = false
    var height: CGFloat?
    @Environment(\.shade) private var shade
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control)
        content
            .foregroundStyle(disabled ? Theme.fg4 : label)
            .padding(.horizontal, Space.m).frame(maxWidth: fullWidth ? .infinity : nil).frame(height: height ?? (fullWidth ? Dim.field : Dim.button))
            .background {
                let s = ShadeColors.of(shade), on = hot && !disabled
                switch kind {
                case .primary where disabled, .danger where disabled: shape.fill(s.selected)
                case .primary: KeyFace(hot: on)
                case .danger: shape.fill(on ? Theme.dangerHover : Theme.danger)
                case .secondary: shape.fill(on ? s.buttonHover : s.button).overlay(shape.strokeBorder(Theme.raisedEdge, lineWidth: 0.5))
                case .ghost: shape.fill(on ? s.hover : .clear)
                }
            }
            .contentShape(Rectangle())
    }
    private var label: Color {
        switch kind {
        case .primary: Theme.onKey
        case .danger: Theme.onDanger
        case .secondary: Theme.fg
        case .ghost: hot ? Theme.fg : Theme.fg2
        }
    }
}

extension View {
    func buttonFace(_ kind: ButtonKind, hot: Bool = false, disabled: Bool = false, fullWidth: Bool = false, height: CGFloat? = nil) -> some View {
        modifier(ButtonFace(kind: kind, hot: hot, disabled: disabled, fullWidth: fullWidth, height: height))
    }
}

/// The one text button.
struct HButton: View {
    let title: String
    var kind = ButtonKind.secondary
    var icon: String?
    var keys: [String] = []
    var fullWidth = false
    var disabled = false
    var help = ""
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        let filled = kind == .primary || kind == .danger
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.system(size: 12)) }
                Text(title).font(filled ? .textSemibold : .textMedium).tracking(TypeTrack.text)
                if !keys.isEmpty { Keycaps(keys: keys, onAct: filled, ink: kind == .danger ? Theme.onDanger : Theme.onKey) }
            }
            .buttonFace(kind, hot: hover, disabled: disabled, fullWidth: fullWidth)
        }
        .buttonStyle(PressStyle(scale: 0.97))
        .disabled(disabled)
        .onHover { hover = $0 }
        .animation(Motion.fast, value: hover)
        .help(help)
    }
}

/// The old name of `HButton` (settings): plain is a Ghost, line a Secondary, fill a Primary. `quiet` is a disabled-looking Ghost.
struct TextButton: View {
    enum Kind { case plain, line, fill }
    let title: String
    var kind = Kind.line
    var icon: String?
    var keys: [String] = []
    var small = false
    var quiet = false
    var disabled = false
    let action: () -> Void
    var body: some View {
        HButton(title: title, kind: kind == .fill ? .primary : kind == .plain || quiet ? .ghost : .secondary, icon: icon, keys: keys, disabled: disabled, action: action)
    }
}

/// A Primary `HButton`.
struct PrimaryButton: View {
    let title: String
    var keys: [String] = []
    var small = false
    let action: () -> Void
    var body: some View { HButton(title: title, kind: .primary, keys: keys, action: action) }
}

/// A Secondary `HButton`.
struct SecondaryButton: View {
    let title: String
    var keys: [String] = []
    var small = false
    let action: () -> Void
    var body: some View { HButton(title: title, kind: .secondary, keys: keys, action: action) }
}

/// The one segmented control (Day / Week / Month, Going?, every choice in Settings): a 28 pt track with 2 pt padding, no edge, and the
/// chosen segment raised on it with text 1. Hover only turns the other labels to text 1.
struct Segmented<T: Hashable>: View {
    let options: [(T, String)]
    let selection: T
    var minWidth: CGFloat = 0
    var enabled = true
    /// Optional tooltip per option (same order as `options`).
    var helps: [String] = []
    let onSelect: (T) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { i, o in
                SegmentButton(title: o.1, on: o.0 == selection, minWidth: minWidth, enabled: enabled) { onSelect(o.0) }
                    .help(i < helps.count ? helps[i] : "")
            }
        }
        .segmentedFrame()
        .animation(Motion.fast, value: selection)
    }
}

private extension View {
    /// The track of `Segmented`.
    func segmentedFrame() -> some View {
        padding(2)
            .background(RoundedRectangle(cornerRadius: Radius.control).fill(Theme.track))
            .fixedSize()
    }
}

struct SegmentButton: View {
    let title: String
    let on: Bool
    var minWidth: CGFloat = 0
    var enabled = true
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        let h = hover && enabled && !on
        Button { if enabled { action() } } label: {
            Text(title).font(on ? .textMedium : .text).tracking(TypeTrack.text)
                .foregroundStyle(!enabled ? Theme.fg4 : on || h ? Theme.fg : Theme.fg2)
                .padding(.horizontal, 10).frame(minWidth: minWidth, minHeight: Dim.segment, maxHeight: Dim.segment)
                .background {
                    if on { RoundedRectangle(cornerRadius: Radius.small).fill(Theme.thumb).shadow(color: .black.opacity(0.12), radius: 1, y: 0.5) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(Motion.fast, value: hover)
    }
}

struct Hairline: View {
    var color: Color = Theme.hair
    var body: some View { Rectangle().fill(color).frame(height: 1) }
}
