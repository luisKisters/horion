import SwiftUI
import AppKit
import HorionKit

// The shared controls (design/design-system/components.md): icon buttons, key hints, buttons, the segmented control, focus ring, cards and menu rows.

/// An SF Symbol, for the two that are not in the app's own set (`PanelIcon`): the tick on a calendar's dot and the big calendar.
struct SFIcon: View {
    let name: String
    let size: CGFloat
    let color: Color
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

/// The one icon button: 28 pt square with a 16 pt glyph, or 22 with 14 (`small`, inside a row); hover is the fill of its surface.
struct IconButton: View {
    let icon: PanelIcon.Name
    /// Its name for VoiceOver and the checks, and its tooltip with the key after two spaces ("Close  esc").
    let name: String
    var small = false
    /// Off where the button shows its word itself (`iconTip`).
    var tooltip = true
    let action: () -> Void
    @State private var hover = false
    @Environment(\.hoverWash) private var wash
    var body: some View {
        let box = small ? Dim.iconButtonSmall : Dim.iconButton
        Button(action: action) {
            PanelIcon(name: icon, size: small ? Dim.iconGlyphSmall : Dim.iconGlyph, color: hover ? Theme.fg : Theme.fg2)
                .frame(width: box, height: box)
                .background(RoundedRectangle(cornerRadius: Radius.small).fill(hover ? wash : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .animation(Motion.fast, value: hover)
        .named(name, tooltip: tooltip)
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
    var body: some View {
        HStack(spacing: Space.xs) {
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
    @Environment(\.shade) private var shade
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control)
        content
            .foregroundStyle(disabled ? Theme.fg4 : label)
            .padding(.horizontal, Space.m).frame(maxWidth: fullWidth ? .infinity : nil).frame(height: fullWidth ? Dim.field : Dim.button)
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
    func buttonFace(_ kind: ButtonKind, hot: Bool = false, disabled: Bool = false, fullWidth: Bool = false) -> some View {
        modifier(ButtonFace(kind: kind, hot: hot, disabled: disabled, fullWidth: fullWidth))
    }
}

/// The one text button.
struct HButton: View {
    let title: String
    var kind = ButtonKind.secondary
    var mark: ButtonMark?
    var keys: [String] = []
    var fullWidth = false
    var disabled = false
    /// The keyboard is on it.
    var focused = false
    var help = ""
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        let filled = kind == .primary || kind == .danger
        Button(action: action) {
            HStack(spacing: Space.s) {
                switch mark {
                case .google?: GoogleMark()
                case .call(let kind)?: CallLogo(kind: kind, size: Dim.iconGlyph, glyphColor: filled ? Theme.onKey : Theme.fg)
                case nil: EmptyView()
                }
                Text(title).font(filled ? .textSemibold : .textMedium).tracking(TypeTrack.text)
                if !keys.isEmpty { Keycaps(keys: keys, onAct: filled, ink: kind == .danger ? Theme.onDanger : Theme.onKey) }
            }
            .buttonFace(kind, hot: hover, disabled: disabled, fullWidth: fullWidth)
            .focusRing(focused)
        }
        .buttonStyle(PressStyle(scale: 0.97))
        .disabled(disabled)
        .onHover { hover = $0 }
        .animation(Motion.fast, value: hover)
        .help(help)
    }
}

/// What a button shows before its words: a brand's own mark.
enum ButtonMark { case google, call(CallLink.Kind) }

/// Join over the whole width, in the open event and on the column's card.
struct JoinButton: View {
    let call: CallLink
    /// ⌘J joins this call.
    let hasKey: Bool
    let action: () -> Void
    var body: some View {
        HButton(title: call.kind == .other ? "Join call" : "Join \(call.name)", kind: .primary, mark: .call(call.kind), keys: hasKey ? ["\u{2318}", "J"] : [], fullWidth: true, action: action)
    }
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
        .accessibilityAddTraits(on ? .isSelected : [])
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(Motion.fast, value: hover)
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(Theme.hair).frame(height: 1) }
}

// MARK: Surfaces and rows

/// Where a list goes on, its rows fade out instead of being cut through a line of text. The fade is as high as the room over a row's
/// text, so the row the keyboard is on stays readable at the edge.
private struct SoftEnds: ViewModifier {
    private struct Beyond: Equatable { var above = false, below = false }
    @State private var beyond = Beyond()
    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Beyond.self) {
                Beyond(above: $0.visibleRect.minY > 1, below: $0.contentSize.height - $0.visibleRect.maxY > 1)
            } action: { beyond = $1 }
            .mask {
                VStack(spacing: 0) {
                    end(beyond.above, from: .bottom)
                    Rectangle()
                    end(beyond.below, from: .top)
                }
            }
    }
    private func end(_ goesOn: Bool, from: UnitPoint) -> some View {
        LinearGradient(colors: [.black, goesOn ? .clear : .black], startPoint: from, endPoint: from == .top ? .bottom : .top).frame(height: Space.s)
    }
}

extension View {
    /// For the `ScrollView` of a list in the window (`SoftEnds`).
    func softEnds() -> some View { modifier(SoftEnds()) }

    /// The 2 pt focus ring, 1 pt outside the control it is on. `inset` 0 for a control with no room around it.
    func focusRing(_ on: Bool, radius: CGFloat = Radius.control, inset: CGFloat = -3) -> some View {
        overlay {
            if on { RoundedRectangle(cornerRadius: radius - inset).strokeBorder(Theme.focus, lineWidth: 2).padding(inset).allowsHitTesting(false) }
        }
    }

    /// Something raised that does not float: the column's cards, the search field.
    func card(hot: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card)
        return background(shape.fill(hot ? Theme.hoverPop : Theme.raised)).overlay(shape.strokeBorder(Theme.raisedEdge, lineWidth: 0.5)).shade(.raised)
    }

    /// Something that floats: menus, dialogs, toasts, notifications. Raised, radius 12, a 0.5 pt edge, the one shadow.
    func surface() -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.surface)
        return background(shape.fill(Theme.raised)).clipShape(shape).overlay(shape.strokeBorder(Theme.floatEdge, lineWidth: 0.5)).popShadow().shade(.raised)
    }

    /// A row of a menu: 28 high or more, its content 8 in, the highlight in the menu's inner radius.
    func menuRow(_ on: Bool) -> some View {
        padding(.horizontal, Space.s).frame(maxWidth: .infinity, minHeight: Dim.row, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.inner).fill(on ? Theme.hoverPop : .clear))
            .contentShape(Rectangle())
    }
}
