import SwiftUI
import AppKit
import HorionKit

/// First launch, on top of the window's content and under Settings. Sign-in stands on an empty calendar; the ready card stands on
/// the real one, which fades in behind it.
struct OnboardingHost: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let step = model.onboarding
        ZStack {
            if step == .signIn { EmptyCalendar().transition(.opacity) }
            if step == .ready { Theme.scrim.contentShape(Rectangle()).onTapGesture {}.transition(.opacity) }
            if let step {
                VStack(spacing: Space.xl) { if step == .signIn { SignInCard() } else { ReadyCard() } }
                    .padding(OnboardingDim.padding)
                    .frame(width: OnboardingDim.card)
                    .surface()
                    .id(step)
                    .transition(.opacity)
            }
        }
        .animation(Motion.base, value: step)
    }
}

private enum OnboardingDim {
    static let card: CGFloat = 360
    static let padding: CGFloat = 24
}

// MARK: Sign in

private struct SignInCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let o = model.services.onboarding, g = model.services.google
        VStack(spacing: Space.l) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56).accessibilityHidden(true)
            Text("Welcome to Horion").font(.title15).tracking(TypeTrack.title).foregroundStyle(Theme.fg)
        }
        if g.config.clientID == nil { withoutGoogle }
        else if g.connecting { waiting(g) }
        else {
            VStack(spacing: Space.s) {
                if let p = g.connectProblem { Note(text: p, warns: true).padding(.bottom, Space.xs) }
                ForEach(Array(o.found.enumerated()), id: \.element) { i, mail in
                    FoundAccountRow(address: mail, on: o.index == i) { model.onboardingSignIn(as: mail) }
                }
                WideButton(title: o.found.isEmpty ? "Continue with Google" : "Use another Google account",
                           kind: o.found.isEmpty ? .primary : .secondary, google: true, focused: o.index == nil && !o.found.isEmpty) { model.onboardingSignIn() }
                if let n = o.note { Note(text: n).padding(.top, Space.xs) }
                if o.found.isEmpty && o.note == nil {
                    HButton(title: o.looking ? "Looking\u{2026}" : "Look for accounts on this Mac", kind: .ghost, disabled: o.looking) { model.lookForAccounts() }
                        .help("macOS asks if Horion may see your calendars. Horion then lists the Google accounts it finds.")
                }
            }
            // the way round Google only for who tried it: a blocked account must not end here
            if !g.gaveUp && g.connectProblem == nil {
                Text("Horion needs a Google account. You can add iCloud and other calendars of this Mac later in Settings.")
                    .font(.small).foregroundStyle(Theme.fg3).multilineTextAlignment(.center).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            } else { VStack(spacing: Space.xs) {
                Text("Google does not work for you?").font(.small).foregroundStyle(Theme.fg3)
                HButton(title: "Use the calendars of this Mac", kind: .ghost) { model.setMacCalendars(true) }
                    .help("iCloud and others from the Calendar app. You can add Google later in Settings.")
            } }
        }
    }

    /// The browser cannot tell Horion that its tab was closed, so both ways out are always here.
    private func waiting(_ g: GoogleAccounts) -> some View {
        VStack(spacing: Space.l) {
            HStack(spacing: Space.s) {
                ProgressView().controlSize(.small)
                Text(g.connectingLine).font(.text).foregroundStyle(Theme.fg2)
            }
            .frame(height: Dim.field)
            HStack(spacing: Space.s) {
                if !g.finishing { HButton(title: "Open the page again") { g.connect() } }
                HButton(title: "Cancel", kind: .ghost) { g.cancelConnect() }
            }
            // Google says no on its own page and sends nothing back: a work account whose admin blocks the app
            if !g.finishing {
                Text("If Google does not let you in, cancel here and use another account.")
                    .font(.small).foregroundStyle(Theme.fg3).multilineTextAlignment(.center).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// A build without Google sign-in still works with the calendars of this Mac.
    private var withoutGoogle: some View {
        VStack(spacing: Space.l) {
            Note(text: "This copy of Horion was built without Google sign-in. It can show the calendars of this Mac.")
            WideButton(title: "Use the calendars of this Mac", kind: .primary) { model.setMacCalendars(true) }
        }
    }
}

private struct FoundAccountRow: View {
    let address: String
    let on: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s) {
                GoogleMark(size: 16)
                Text(address).font(.textMedium).foregroundStyle(Theme.fg).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                SFIcon(name: "chevron.right", size: 10, color: Theme.fg3)
            }
            .buttonFace(.secondary, hot: hover, fullWidth: true)
            .overlay { if on { RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Theme.focus, lineWidth: 2) } }
        }
        .buttonStyle(PressStyle(scale: 0.98))
        .onHover { hover = $0 }
        .animation(Motion.fast, value: hover)
        .accessibilityLabel("Sign in as \(address)")
    }
}

private struct Note: View {
    let text: String
    var warns = false
    var body: some View {
        Text(text).font(.text).foregroundStyle(warns ? Theme.replyNo : Theme.fg2).multilineTextAlignment(.center).lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct WideButton: View {
    let title: String
    let kind: ButtonKind
    var google = false
    var focused = false
    var keys: [String] = []
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s) {
                if google { GoogleMark(size: 16) }
                Text(title).font((kind == .primary || kind == .danger) ? .textSemibold : .textMedium)
                if !keys.isEmpty { Keycaps(keys: keys, onAct: kind == .primary) }
            }
            .buttonFace(kind, hot: hover, fullWidth: true)
            .overlay { if focused { RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Theme.focus, lineWidth: 2) } }
        }
        .buttonStyle(PressStyle(scale: 0.98))
        .onHover { hover = $0 }
        .animation(Motion.fast, value: hover)
    }
}

/// Google's sign-in mark in its four colours, as its brand rules ask.
private struct GoogleMark: View {
    let size: CGFloat
    var body: some View {
        Canvas { ctx, sz in
            let k = CGAffineTransform(scaleX: sz.width / 18, y: sz.height / 18)
            for (color, d) in GoogleBrand.mark {
                var p = Path(); PanelIcon.svg(&p, d)
                ctx.fill(p.applying(k), with: .color(color))
            }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
}

// MARK: Ready

private struct ReadyCard: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let o = model.services.onboarding, account = model.services.google.accounts.first
        VStack(spacing: Space.s) {
            Text(account?.gotNothing == true ? "You\u{2019}re signed in" : "You\u{2019}re set").font(.title15).tracking(TypeTrack.title).foregroundStyle(Theme.fg)
            if let account {
                Text(account.email).font(.text).foregroundStyle(Theme.fg2).lineLimit(1).truncationMode(.middle)
                if account.error != nil || account.needsReconnect { Note(text: account.statusLine, warns: true).padding(.top, Space.xs) }
                else if account.lastSync == nil { Text("Getting your calendars\u{2026}").font(.small).foregroundStyle(Theme.fg3) }
            }
        }
        VStack(spacing: Space.xs) {
            row("Remind me of events", isOn: model.settings.remindsOf != .nothing) { model.settings.remindsOf = model.settings.remindsOf == .nothing ? .all : .nothing }
            row("Open at login", isOn: o.opensAtLogin) { o.opensAtLogin.toggle() }
        }
        WideButton(title: "Open calendar", kind: .primary, keys: ["\u{21A9}"]) { model.finishOnboarding() }
    }

    private func row(_ title: String, isOn: Bool, _ toggle: @escaping () -> Void) -> some View {
        HStack {
            Text(title).font(.text).foregroundStyle(Theme.fg)
            Spacer(minLength: Space.m)
            PanelSwitch(label: "", isOn: isOn, action: toggle).accessibilityLabel(title)
        }
        .frame(height: Dim.field)
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
    }
}

// MARK: The calendar before there is one

/// An empty week in the calendar's own measures, with a few grey events that fade in one after the other.
private struct EmptyCalendar: View {
    @State private var shown = false
    /// Column, first hour line, hours.
    private static let events: [(day: CGFloat, hour: CGFloat, length: CGFloat)] = [(0, 2, 1.5), (1, 5.5, 1), (2, 1, 1), (5, 3, 2), (6, 6.5, 1)]
    private static let hour: CGFloat = 60

    var body: some View {
        GeometryReader { geo in
            let gutter = Dim.hourGutter, top = Dim.toolbarHeight + Dim.dayHeaderHeight
            let width = max(1, (geo.size.width - 2 * ChromeDim.gap - gutter) / 7)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    var lines = Path()
                    for y in stride(from: top, to: size.height, by: Self.hour) { lines.move(to: CGPoint(x: gutter, y: y)); lines.addLine(to: CGPoint(x: size.width, y: y)) }
                    ctx.stroke(lines, with: .color(Theme.hair), lineWidth: 1)
                }
                ForEach(Self.events.indices, id: \.self) { i in
                    let e = Self.events[i]
                    RoundedRectangle(cornerRadius: Radius.event, style: .continuous).fill(Theme.selected)
                        .frame(width: width - Space.xs, height: e.length * Self.hour - 2)
                        .offset(x: gutter + e.day * width, y: top + e.hour * Self.hour + 1)
                        .opacity(shown ? 1 : 0)
                        .animation(Motion.base?.delay(Double(i) * 0.06), value: shown)
                }
            }
            .background(Theme.sheet)
            .clipShape(RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous))
            .padding(ChromeDim.gap)
        }
        .background(Theme.window)
        .contentShape(Rectangle())
        .onAppear { shown = true }
        .accessibilityHidden(true)
    }
}
