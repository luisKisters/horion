import SwiftUI
import AppKit

// The design tokens (design/design-system/foundations.md, "New look" 2026-12-23): soft graphite in Dark, a white sheet in Light.
// Every value is written down here once. Tests/HorionTests/LookTests.swift checks each text and background pair for 4.5:1.

extension Color {
    init(hex: String) {
        var h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        let v = UInt64(h, radix: 16) ?? 0
        self.init(.sRGB, red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255, opacity: 1)
    }
    /// Dynamic color following the effective appearance (dark first).
    static func dyn(_ dark: Color, _ light: Color) -> Color { dyn { $0 ? dark : light } }
    static func dyn(_ color: @escaping (_ dark: Bool) -> Color) -> Color {
        Color(nsColor: NSColor(name: nil) { ap in NSColor(color(ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)) })
    }
    /// One `InkRGB` role in both appearances, stronger under "Increase contrast".
    static func ink(_ role: @escaping (InkRGB) -> RGB) -> Color { dyn { role(.of($0)).color } }
    /// One `InkRGB` role at an alpha (the alpha may differ per appearance).
    static func ink(_ role: (InkRGB) -> RGB, _ darkAlpha: Double, _ lightAlpha: Double) -> Color {
        dyn(role(.dark).color.opacity(darkAlpha), role(.light).color.opacity(lightAlpha))
    }
}

/// The one colour table. `Theme` (SwiftUI), `EventPainter.Ink` (CoreGraphics) and `Palettes` (event colours) all derive from it.
struct InkRGB: Equatable {
    /// The window surface (right column), the sheet the calendar lies on, and what is raised above either (fields, buttons, cards, menus).
    let window, sheet, raised: RGB
    /// A group of rows on something raised.
    let group: RGB
    /// Text: 1 content, 2 times and secondary rows, 3 labels and placeholders. 4 is for disabled controls only.
    var fg, fg2, fg3, fg4: RGB
    /// Hover on the sheet, on the window surface and on something raised.
    let hover, hoverWindow, hoverRaised: RGB
    /// The selected row, also the track of a segmented control or a switch. On something raised it needs its own step.
    let selected, selectedRaised: RGB
    /// Hover inside a selected band (a day in the mini month's week).
    let selectedHover: RGB
    /// The chosen segment.
    let thumb: RGB
    /// Hour lines, and the stronger line: month seam, edges of raised surfaces.
    var hair, hairStrong: RGB
    /// A small filled pill or avatar with text 1 on it.
    let chip: RGB
    /// Red, only for now. `onLive` is the text of the now pill.
    let live, onLive: RGB
    let focus: RGB
    let ok, warn, danger: RGB
    /// A neutral button on the sheet or the window, on something raised, and their hovers.
    let button, buttonHover, buttonRaised, buttonRaisedHover: RGB
    /// The key finish of a primary button (top and bottom of the face, then of its edge), its hover and its label.
    let keyTop, keyBottom, keyEdgeTop, keyEdgeBottom, keyHover, onKey: RGB

    static let dark = InkRGB(
        window: RGB(hex: "#141416"), sheet: RGB(hex: "#1C1C1E"), raised: RGB(hex: "#262629"), group: RGB(hex: "#1F1F22"),
        fg: RGB(hex: "#EDEDED"), fg2: RGB(hex: "#B8B8B8"), fg3: RGB(hex: "#9A9A9A"), fg4: RGB(hex: "#5C5C60"),
        hover: RGB(hex: "#262629"), hoverWindow: RGB(hex: "#232326"), hoverRaised: RGB(hex: "#313135"),
        selected: RGB(hex: "#2D2D31"), selectedRaised: RGB(hex: "#313135"), selectedHover: RGB(hex: "#232326"), thumb: RGB(hex: "#434348"),
        hair: RGB(hex: "#2A2A2D"), hairStrong: RGB(hex: "#3A3A3E"), chip: RGB(hex: "#3A3A3E"),
        live: RGB(hex: "#FF6B5F"), onLive: RGB(hex: "#141416"), focus: RGB(hex: "#6E9BF5"),
        ok: RGB(hex: "#6CC58A"), warn: RGB(hex: "#E5B44A"), danger: RGB(hex: "#FF7B72"),
        button: RGB(hex: "#2A2A2D"), buttonHover: RGB(hex: "#343438"), buttonRaised: RGB(hex: "#37373B"), buttonRaisedHover: RGB(hex: "#414146"),
        keyTop: RGB(hex: "#FFFFFF"), keyBottom: RGB(hex: "#F0F0F0"), keyEdgeTop: RGB(hex: "#E8E8E8"), keyEdgeBottom: RGB(hex: "#CDCDCD"),
        keyHover: RGB(hex: "#E2E2E2"), onKey: RGB(hex: "#1C1C1E"))
    static let light = InkRGB(
        window: RGB(hex: "#F2F2F3"), sheet: RGB(hex: "#FFFFFF"), raised: RGB(hex: "#FFFFFF"), group: RGB(hex: "#F7F7F8"),
        fg: RGB(hex: "#1A1A1A"), fg2: RGB(hex: "#555555"), fg3: RGB(hex: "#666666"), fg4: RGB(hex: "#B4B4B7"),
        hover: RGB(hex: "#F0F0F1"), hoverWindow: RGB(hex: "#EAEAEC"), hoverRaised: RGB(hex: "#F0F0F1"),
        selected: RGB(hex: "#E6E6E8"), selectedRaised: RGB(hex: "#E9E9EB"), selectedHover: RGB(hex: "#F2F2F3"), thumb: RGB(hex: "#FFFFFF"),
        hair: RGB(hex: "#EBEBEC"), hairStrong: RGB(hex: "#D4D4D6"), chip: RGB(hex: "#D4D4D6"),
        live: RGB(hex: "#C9372C"), onLive: RGB(hex: "#FFFFFF"), focus: RGB(hex: "#2F6BDC"),
        ok: RGB(hex: "#2F7A4B"), warn: RGB(hex: "#8A5A00"), danger: RGB(hex: "#B4382D"),
        button: RGB(hex: "#FFFFFF"), buttonHover: RGB(hex: "#F4F4F5"), buttonRaised: RGB(hex: "#FFFFFF"), buttonRaisedHover: RGB(hex: "#F4F4F5"),
        keyTop: RGB(hex: "#363636"), keyBottom: RGB(hex: "#2A2A2A"), keyEdgeTop: RGB(hex: "#1C1C1C"), keyEdgeBottom: RGB(hex: "#0F0F0F"),
        keyHover: RGB(hex: "#444444"), onKey: RGB(hex: "#FFFFFF"))
    /// "Increase contrast" of macOS: stronger lines (edges 3:1) and secondary text (7:1). Everything else stays.
    private static let darkStrong = dark.strong(fg2: "#DCDCDC", fg3: "#C8C8CA", hair: "#4C4C51", hairStrong: "#7E7E84")
    private static let lightStrong = light.strong(fg2: "#333335", fg3: "#434346", hair: "#BBBBBF", hairStrong: "#7C7C81")
    private func strong(fg2: String, fg3: String, hair: String, hairStrong: String) -> InkRGB {
        var t = self
        t.fg2 = RGB(hex: fg2); t.fg3 = RGB(hex: fg3); t.hair = RGB(hex: hair); t.hairStrong = RGB(hex: hairStrong)
        return t
    }
    /// The setting as it is now. `RootView` keeps it up to date and draws everything again when it changes.
    nonisolated(unsafe) static var strongContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    static func of(_ dark: Bool, strong: Bool = strongContrast) -> InkRGB { strong ? (dark ? darkStrong : lightStrong) : dark ? .dark : .light }

    /// Today's column: the sheet 4 % toward the text.
    var todayTint: RGB { sheet.mixed(with: fg, 0.04) }
    static let black = RGB(0, 0, 0), white = RGB(1, 1, 1)
    /// The red Delete button: a white label passes 5:1 on it in both looks.
    static let dangerFill = RGB(hex: "#C9372C"), dangerHover = RGB(hex: "#B02F25")
    /// A calendar with no colour.
    static let neutralHex = "#888888"
}

/// The surface a control sits on. It picks the hover, the selected row and the neutral button (`.shade(_:)`).
enum Shade: CaseIterable, Sendable {
    /// The window surface: right column.
    case window
    /// The calendar sheet.
    case sheet
    /// Menus, dialogs, cards, toasts.
    case raised
}

/// What sits on one surface, in both looks.
struct ShadeColors {
    let hover, selected, button, buttonHover: Color
    static func of(_ s: Shade) -> ShadeColors {
        switch s { case .window: window; case .sheet: sheet; case .raised: raised }
    }
    private static let window = ShadeColors(hover: .ink(\.hoverWindow), selected: .ink(\.selected), button: .ink(\.button), buttonHover: .ink(\.buttonHover))
    private static let sheet = ShadeColors(hover: .ink(\.hover), selected: .ink(\.selected), button: .ink(\.button), buttonHover: .ink(\.buttonHover))
    private static let raised = ShadeColors(hover: .ink(\.hoverRaised), selected: .ink(\.selectedRaised), button: .ink(\.buttonRaised), buttonHover: .ink(\.buttonRaisedHover))
}

enum Theme {
    /// The window surface: behind the sheet, and the right column.
    static let window = Color.ink(\.window)
    /// The sheet the calendar lies on.
    static let sheet = Color.ink(\.sheet)
    /// Fields, buttons, cards, menus, dialogs, toasts.
    static let raised = Color.ink(\.raised)
    /// The 0.5 pt edge of something raised: only Light needs one, and Dark under "Increase contrast".
    static let raisedEdge = Color.dyn { $0 && !InkRGB.strongContrast ? .clear : InkRGB.of($0).hairStrong.color }
    /// The 0.5 pt edge of a floating surface (menu, dialog, toast).
    static let floatEdge = Color.ink(\.hairStrong)

    /// Text 1: content. Text 2: times, secondary rows. Text 3: labels, placeholders. `fg4` is for disabled controls only.
    static let fg = Color.ink(\.fg)
    static let fg2 = Color.ink(\.fg2)
    static let fg3 = Color.ink(\.fg3)
    static let fg4 = Color.ink(\.fg4)

    /// Hover on the sheet, on the window surface, and on something raised (menus, dialogs).
    static let hover = Color.ink(\.hover)
    static let hoverRail = Color.ink(\.hoverWindow)
    static let hoverPop = Color.ink(\.hoverRaised)
    static let selected = Color.ink(\.selected)
    /// Hover inside a selected band (a day in the mini month's week).
    static let selectedHover = Color.ink(\.selectedHover)
    /// A group of rows on something raised (Settings).
    static let groupFill = Color.ink(\.group)
    /// The track of a segmented control or a switch that is off, and the chosen segment on it.
    static let track = Color.ink(\.selected)
    static let thumb = Color.ink(\.thumb)

    /// A switch that is off, and its knob.
    static let switchOff = Color.dyn(Color(hex: "#55555A"), Color(hex: "#C4C4C8"))
    static let knob = Color.white

    /// Hour lines and the few rules there are. `hair2`: the month seam, stronger edges.
    static let hair = Color.ink(\.hair)
    static let hair2 = Color.ink(\.hairStrong)
    /// A small filled pill or avatar with text 1 on it.
    static let chip = Color.ink(\.chip)
    static let scrim = Color.dyn(InkRGB.black.color.opacity(0.45), InkRGB.black.color.opacity(0.22))
    static let live = Color.ink(\.live)
    /// The 2 pt focus ring.
    static let focus = Color.ink(\.focus)

    /// A calendar's colour as a dot, square or swatch. Never use the raw hex.
    static func calendarMark(_ hex: String) -> Color { Color.dyn(Palettes.cc(hex, dark: true).color, Palettes.cc(hex, dark: false).color) }

    // The accent is ink: today's date and the switch that is on are text 1 with sheet-coloured text.
    static let act = fg
    static let onAct = sheet
    /// The label of a primary button (`KeyFace`).
    static let onKey = Color.ink(\.onKey)

    static let gutterWidth: CGFloat = Dim.hourGutter
}

enum Dim {
    static let panelWidth: CGFloat = 300
    static let hourGutter: CGFloat = 52
    static let toolbarHeight: CGFloat = 48
    static let dayHeaderHeight: CGFloat = 36
    /// The gap between the window edge and the sheet, on all four sides.
    static let sheetGap: CGFloat = 6
    /// Column rows, menu rows.
    static let row: CGFloat = 28
    /// Fields, search, a button over the full width.
    static let field: CGFloat = 32
    /// Every other text button, the segmented control.
    static let button: CGFloat = 28
    /// A row of Settings.
    static let settingsRow: CGFloat = 40
    /// One segment inside the 2 pt padding of its track.
    static let segment: CGFloat = 24
    /// Icon buttons in a header or a panel (16 pt glyph).
    static let iconButton: CGFloat = 28
    static let iconGlyph: CGFloat = 16
    /// Icon buttons inside a row (14 pt glyph).
    static let iconButtonSmall: CGFloat = 22
    static let iconGlyphSmall: CGFloat = 14
    /// The dot of a calendar in a list.
    static let dot: CGFloat = 8
}

/// Event block shape: a filled block, no bar.
enum EventShape {
    /// The hatch of a maybe block: 135 degree bands, 5 pt on, 5 pt off.
    static let hatch: CGFloat = 5
}

/// Spacing scale: 2 · 4 · 6 · 8 · 12 · 16 · 24.
enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
}

/// Corners. A shape inside another with a gap between them uses the outer radius minus the gap, and never less than 4.
enum Radius {
    /// The macOS 26 window.
    static let window: CGFloat = 16
    /// The calendar sheet: the window minus `Dim.sheetGap`.
    static let sheet: CGFloat = window - Dim.sheetGap
    /// Menus, popovers, dialogs, toasts.
    static let surface: CGFloat = 12
    /// Buttons, fields, rows, cards, the segmented track.
    static let control: CGFloat = 8
    static let row: CGFloat = control
    static let card: CGFloat = control
    /// A row inside a menu's 4 pt padding.
    static let inner: CGFloat = surface - Space.xs
    /// A segment inside its 2 pt padding, icon buttons, the date of today.
    static let small: CGFloat = 6
    static let event: CGFloat = 6
    /// Things 10 to 16 pt high (squares, keycaps, the now pill): they stay squares.
    static let mark: CGFloat = 4
    static let check: CGFloat = mark
    static let swatch: CGFloat = mark
    static let bar: CGFloat = 1.5
}

/// Shadows only exist on surfaces above the window.
extension View {
    func popShadow() -> some View { shadow(color: Color.dyn(InkRGB.black.color.opacity(0.55), InkRGB.black.color.opacity(0.12)), radius: 24, y: 12) }
}

// MARK: Motion

/// One curve: 120 ms for hover and fills, 200 ms for something that opens or changes. Everything is instant under Reduce Motion.
@MainActor
enum Motion {
    /// Snapshots and perf runs render settled frames.
    static var forcedInstant = false
    static var reduced: Bool { forcedInstant || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static func curve(_ d: Double) -> Animation? { reduced ? nil : Animation.timingCurve(0.22, 0.61, 0.36, 1, duration: d) }
    static var fast: Animation? { curve(0.12) }
    static var base: Animation? { curve(0.20) }
    static var spring: Animation? { reduced ? nil : .spring(response: 0.32, dampingFraction: 1) }
}

struct RGB: Equatable {
    var r: Double, g: Double, b: Double
    init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
    init(hex: String) {
        let v = UInt64(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        self.init(Double((v >> 16) & 255) / 255, Double((v >> 8) & 255) / 255, Double(v & 255) / 255)
    }
    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: 1) }
    var cg: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    func mixed(with o: RGB, _ t: Double) -> RGB { RGB(r + (o.r - r) * t, g + (o.g - g) * t, b + (o.b - b) * t) }
    /// "#RRGGBB".
    var hex: String { String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded())) }
}

/// The colours of one calendar's events: its hue (OKLCH) at fixed lightness and chroma, so every calendar is equally strong and every
/// text pair keeps its contrast (design/design-system/foundations.md, "Events"). Text is neutral.
struct EventPalette: Equatable {
    /// At rest, under the pointer, and the hatch bands of a maybe.
    let fill, hover, hatch: RGB
    let title, time: RGB
    /// Selected: the solid colour, with its text.
    let solid, onSolid: RGB
    /// The calendar's dot. In Light it is lighter than `solid`, which carries white text: at that depth orange and yellow turn brown.
    let mark: RGB
    let past, pastTitle, pastTime: RGB
    /// The 1 pt edge of a declined event.
    let edge: RGB

    init(hex: String, dark: Bool) {
        let (_, c0, h) = ColorMath.oklch(RGB(hex: hex))
        let k = c0 < 0.03 ? 0.12 : 1           // a grey calendar stays grey
        func at(_ l: Double, _ c: Double) -> RGB { ColorMath.fromOklch(l, c * k, h) }
        fill = dark ? at(0.38, 0.085) : at(0.925, 0.05)
        hover = dark ? at(0.41, 0.09) : at(0.90, 0.06)
        hatch = dark ? at(0.44, 0.095) : at(0.88, 0.07)
        title = RGB(hex: dark ? "#F2F2F2" : "#1A1A1A"); time = RGB(hex: dark ? "#D2D2D2" : "#4A4A4A")
        solid = dark ? at(0.74, 0.13) : at(0.50, 0.15)
        mark = dark ? solid : at(0.60, 0.16)
        onSolid = RGB(hex: dark ? "#111111" : "#FFFFFF")
        past = dark ? at(0.31, 0.045) : at(0.955, 0.014)
        pastTitle = RGB(hex: dark ? "#C2C2C2" : "#505050"); pastTime = RGB(hex: dark ? "#A6A6A6" : "#666666")
        edge = dark ? at(0.38, 0.085) : at(0.80, 0.06)
    }
}

enum Palettes {
    nonisolated(unsafe) private static var cache: [String: EventPalette] = [:]
    private static let lock = NSLock()
    /// The calendar's colour as a dot, swatch or square.
    static func cc(_ hex: String, dark: Bool) -> RGB { palette(barHex: hex, fillHex: nil, dark: dark).mark }

    /// `barHex` is the calendar's colour, `fillHex` the event's own colour, which replaces it.
    static func palette(barHex: String, fillHex: String?, dark: Bool) -> EventPalette {
        let hex = (fillHex ?? barHex).uppercased()
        let key = hex + (dark ? "|d" : "|l")
        lock.lock(); defer { lock.unlock() }
        if let c = cache[key] { return c }
        let out = EventPalette(hex: hex, dark: dark)
        if cache.count > 2000 { cache.removeAll() }
        cache[key] = out
        return out
    }
}

/// Section label (`label`): sentence case, 12 / 500, text 2.
struct MicroLabel: View {
    let text: String
    var color: Color = Theme.fg2
    var body: some View { Text(Self.sentence(text)).font(.label).foregroundStyle(color) }
    /// "SIDE PROJECT" or "side project" -> "Side project".
    static func sentence(_ s: String) -> String {
        let l = s.lowercased()
        return l.prefix(1).uppercased() + l.dropFirst()
    }
}

// MARK: Status and destructive tokens

extension Theme {
    /// Reply marks in the participant list: going, maybe, declined (the status colours ok / warn / danger, ≥ 4.5:1 on bg).
    static let replyYes = Color.ink(\.ok)
    static let replyMaybe = Color.ink(\.warn)
    static let replyNo = Color.ink(\.danger)
    /// Destructive actions: the red split button of the delete dialog, "Discard changes" in a menu.
    static let danger = InkRGB.dangerFill.color
    static let dangerHover = InkRGB.dangerHover.color
    static let onDanger = Color(hex: "#FFFFFF")
}

// MARK: The surface a control sits on

private struct ShadeKey: EnvironmentKey { static let defaultValue: Shade = .sheet }
extension EnvironmentValues {
    /// Set it with `.shade(_:)` where a surface is painted.
    var shade: Shade {
        get { self[ShadeKey.self] }
        set { self[ShadeKey.self] = newValue }
    }
    /// The hover fill of that surface.
    var hoverWash: Color { ShadeColors.of(shade).hover }
}

extension View {
    func shade(_ s: Shade) -> some View { environment(\.shade, s) }
}
