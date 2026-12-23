import SwiftUI
import AppKit
import HorionKit

// Controls of the right column (design/mockup-v4 `.ds`, from the v3 "Detail" and "today column, up next" rules).

enum PanelMetrics {
    /// One column, one width.
    static let width: CGFloat = Dim.panelWidth
    /// The event panel's lines: icons start at `inset`, texts at `inset + icon + gap`, everything ends `inset` before the edge.
    static let inset: CGFloat = 16
    static let icon: CGFloat = 16
    static let gap: CGFloat = 12
    static let row: CGFloat = Dim.row
    static let rowGap: CGFloat = 4
    /// An icon button's glyph, not its hover fill, ends on the right line.
    static let iconBleed: CGFloat = -(Dim.iconButton - Dim.iconGlyph) / 2
    static let smallIconBleed: CGFloat = -(Dim.iconButtonSmall - Dim.iconGlyphSmall) / 2
}

enum PanelFocus: Hashable { case title, date, start, end, place, guest, video, notes }

/// `.in`: a field that looks like text until hovered (wash) or focused (window colour, 1.5 pt ring).
/// Its text stays on the column line: the 7 pt padding hangs out to the left.
struct PanelInputChrome: ViewModifier {
    var focused: Bool
    var editable: Bool
    var bad = false
    var hang = true
    var height: CGFloat? = 26
    @State private var hover = false
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 7)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: Radius.control).fill(focused ? Theme.raised : (hover && editable ? Theme.hoverRail : Color.clear)))
            .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(bad ? Theme.live : (focused ? Theme.focus : Color.clear), lineWidth: 1.5))
            .padding(.vertical, 1)
            .padding(.leading, hang ? -7 : 0)
            .onHover { hover = $0 }
            .animation(Motion.fast, value: hover)
            .animation(Motion.fast, value: focused)
    }
}

extension View {
    func panelInput(focused: Bool, editable: Bool, bad: Bool = false, hang: Bool = true, height: CGFloat? = 26) -> some View {
        modifier(PanelInputChrome(focused: focused, editable: editable, bad: bad, hang: hang, height: height))
    }
}

extension View {
    /// Placeholder in fg3 at regular weight (a TextField prompt takes the field's font and the system colour).
    func panelPlaceholder(_ text: String, when empty: Bool, font: Font = .text) -> some View {
        overlay(alignment: .topLeading) {
            if empty { Text(text).font(font).foregroundStyle(Theme.fg3).lineLimit(1).allowsHitTesting(false) }
        }
    }
}

/// `.in.is-bad`: a short shake.
struct PanelShake: GeometryEffect {
    var travel: CGFloat
    var animatableData: CGFloat {
        get { travel }
        set { travel = newValue }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 3 * sin(travel * .pi * 2), y: 0))
    }
}

/// A field that commits on Return or when it loses focus (times, date, video link). A refused value puts the real one back with a shake;
/// an accepted one is replaced by the model's text ("930" becomes "09:30").
struct PanelCommitField: View {
    @Environment(AppModel.self) private var model
    /// For VoiceOver.
    let name: String
    let value: String
    var placeholder: String?
    var centered = false
    var tabular = false
    let editable: Bool
    let focusKey: PanelFocus
    var focus: FocusState<PanelFocus?>.Binding
    /// Returns false to refuse the text.
    let commit: (String) -> Bool
    var onReturn: () -> Void = {}
    /// Typing (the field's picker follows it).
    var onType: (String) -> Void = { _ in }
    /// Changes when a picker chose a value: the field takes the model's text although it keeps the keyboard.
    var resync = 0
    @State private var text = ""
    @State private var bad = false
    @State private var shakes: CGFloat = 0
    /// A commit was accepted while the field kept the focus: take the model's text when it arrives.
    @State private var accepted = false
    /// The text the last commit took: leaving the field does not write it again.
    @State private var taken: String?

    var body: some View {
        let focused = focus.wrappedValue == focusKey
        let font: Font = tabular ? .textTab : .text
        // the field is as wide as its text
        Text(editable ? (text.isEmpty ? " " : text) : value).font(font).foregroundStyle(Theme.fg).lineLimit(1).fixedSize()
            .opacity(editable ? 0 : 1)
            .overlay {
                if editable {
                    TextField("", text: $text)
                        .textFieldStyle(.plain).font(font).foregroundStyle(Theme.fg)
                        .multilineTextAlignment(centered ? .center : .leading)
                        .accessibilityLabel(name)
                        .focused(focus, equals: focusKey)
                        .onSubmit { apply(); onReturn() }
                        .panelPlaceholder(placeholder ?? "", when: placeholder != nil && text.isEmpty)
                }
            }
        .panelInput(focused: focused && editable, editable: editable, bad: bad, hang: !centered)
        .modifier(PanelShake(travel: shakes))
        .onAppear { text = value }
        .onChange(of: value) { _, v in if !focused || !editable || accepted { text = v; accepted = false } }
        .onChange(of: focused) { _, f in
            guard !f && editable else { return }
            apply()
            text = value; accepted = false
        }
        .onChange(of: text) { _, t in
            bad = false; taken = nil
            if focused && editable && t != value { model.panelMenus.pending = apply; onType(t) }
        }
        .onChange(of: resync) { _, _ in text = value; accepted = false }
    }

    private func apply() {
        model.panelMenus.pending = nil
        guard text != value, text != taken else { return }
        if commit(text) { accepted = true; taken = text } else {
            text = value
            withAnimation(Motion.base) { shakes += 1 }
            after(0.01) { bad = true }
        }
    }
}

/// `.tg2`: 26 x 15 switch with its label, on its own line.
struct PanelSwitch: View {
    let label: String
    let isOn: Bool
    /// The keyboard is on it: a 2 pt focus ring around the track, 2 pt out.
    var focused = false
    let action: () -> Void
    @State private var hover = false
    /// A 26 x 16 track without an edge, ink when on; a 12 pt knob
    /// that travels 10; the label in `small` fg2, fg1 under the pointer. An empty label leaves the switch alone.
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack(alignment: .leading) {
                    Capsule().fill(isOn ? Theme.act : Theme.switchOff)
                        .frame(width: 26, height: 16)
                        .overlay { if focused { Capsule().strokeBorder(Theme.focus, lineWidth: 2).padding(-3) } }
                    Circle().fill(isOn ? Theme.onAct : Theme.knob).frame(width: 12, height: 12).offset(x: isOn ? 12 : 2)
                }
                if !label.isEmpty { Text(label).font(.small).foregroundStyle(hover ? Theme.fg : Theme.fg2) }
            }
            .frame(height: 26).contentShape(Rectangle())
            .animation(Motion.base, value: isOn)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        // A Toggle as its representation has no element of its own in the window's tree: nobody could find the switch.
        .accessibilityAddTraits(.isToggle).accessibilityValue(isOn ? "On" : "Off")
    }
}

/// `.ibtn`: 26 pt square, radius 6, fg2, a Ghost: the hover fill of the shade it sits on.
struct PanelIconButton: View {
    let icon: PanelIcon.Name
    var size = Dim.iconButton
    var glyph = Dim.iconGlyph
    let action: () -> Void
    @State private var hover = false
    @Environment(\.hoverWash) private var wash
    var body: some View {
        Button(action: action) {
            PanelIcon(name: icon, size: glyph, color: hover ? Theme.fg : Theme.fg2)
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: Radius.small).fill(hover ? wash : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .animation(Motion.fast, value: hover)
    }
}

/// design/call-link round 3 `.cp--sm`: a small copy icon (22 pt, fg3, no fill until hovered), always shown. Hovering shows a
/// "Copy link" tip above it; a click copies and turns the icon into a check, with the tip saying "Copied", for 1.5 s.
struct CopyLinkButton: View {
    let copy: () -> Bool
    @State private var hover = false
    @Environment(\.hoverWash) private var wash
    @State private var copiedAt: Date?
    static let feedback: TimeInterval = 1.5

    var body: some View {
        let copied = copiedAt != nil
        let tip = copied ? "Copied" : "Copy link"
        Button {
            guard copy() else { return }
            let now = Date()
            copiedAt = now
            after(Self.feedback) { if copiedAt == now { copiedAt = nil } }
        } label: {
            PanelIcon(name: copied ? .check : .copy, size: Dim.iconGlyphSmall, color: hover || copied ? Theme.fg : Theme.fg3)
                .frame(width: Dim.iconButtonSmall, height: Dim.iconButtonSmall)
                .background(RoundedRectangle(cornerRadius: Radius.small).fill(hover ? wash : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .iconTip(hover || copied ? tip : nil, .topTrailing)
        .animation(Motion.fast, value: hover)
        .accessibilityLabel(tip)
    }
}

extension View {
    /// A small label above (or below) an icon button, at once and not after the system tooltip's wait; nil hides it.
    func iconTip(_ text: String?, _ edge: Alignment) -> some View {
        overlay(alignment: edge) {
            if let text {
                Text(text).font(.small).tracking(TypeTrack.small).foregroundStyle(Theme.fg).fixedSize()
                    .padding(.horizontal, 7).frame(height: 20)
                    .background(RoundedRectangle(cornerRadius: Radius.small).fill(Theme.chip))
                    .background(RoundedRectangle(cornerRadius: Radius.small).fill(Theme.raised))
                    .overlay(RoundedRectangle(cornerRadius: Radius.small).strokeBorder(Theme.hair2, lineWidth: 1))
                    .offset(x: edge == .topTrailing ? 4 : 0, y: edge.vertical == .top ? -(20 + 6) : 20 + 6)
                    .allowsHitTesting(false).accessibilityHidden(true)
                    .transition(.opacity)
            }
        }
        .zIndex(text == nil ? 0 : 1)
        .animation(Motion.fast, value: text)
    }
}

/// A keyboard stop of the panel (design/mockup-v20, `PanelTabOrder`): a switch, button or menu the keyboard is on gets the 2 pt
/// focus ring (a text field shows its own focus); while Option is held every stop shows its jump letter.
struct PanelStopMark: ViewModifier {
    @Environment(AppModel.self) private var model
    let stop: PanelStop
    var radius: CGFloat = Radius.row
    var inset: CGFloat = -3

    func body(content: Content) -> some View {
        let ring = model.panelMenus.stop == stop && !stop.isText
        let letter = model.panelMenus.jumpLetters ? stop.jumpLetter : nil
        content
            .overlay {
                if ring {
                    RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.focus, lineWidth: 2).padding(inset).allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topLeading) {
                if let letter {
                    Text(String(letter).uppercased()).font(.smallTabSemibold).foregroundStyle(Theme.window)
                        .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16)
                        .background(RoundedRectangle(cornerRadius: Radius.mark).fill(Theme.fg))
                        .offset(x: -10, y: -8)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .animation(Motion.fast, value: letter != nil)
    }
}

extension View {
    func panelStop(_ s: PanelStop, radius: CGFloat = Radius.row, inset: CGFloat = -3) -> some View {
        modifier(PanelStopMark(stop: s, radius: radius, inset: inset))
    }
}
