import SwiftUI
import AppKit
import HorionKit

/// The meeting notifications (design/mockup-v23): a floating panel at the top right of the screen, over every app and in full
/// screen, 8 under the menu bar and 12 from the screen edge. It never takes focus from the app in front.
/// Made by the app delegate only, so headless runs never show it.
@MainActor
final class MeetingAlertPanel {
    static var shared: MeetingAlertPanel?

    /// Room around the notifications for `popShadow` (radius 24, 12 down). The window is see-through there and lets clicks pass.
    static let shadowSide: CGFloat = 28, shadowBottom: CGFloat = 40, top: CGFloat = 8, edge: CGFloat = 12

    private let model: AppModel
    private let panel: AlertWindow
    private let host: FirstClickHostingView<AnyView>

    init(model: AppModel) {
        self.model = model
        panel = AlertWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.canHide = false   // hiding Horion (⌃⌘R, ⌘H) keeps the notifications; ✕, Join and expiry remove them
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        // A screen share or a recording leaves the notifications out (the title of the next meeting can be private); you still see them.
        panel.sharingType = .none
        host = FirstClickHostingView(rootView: AnyView(MeetingAlertStack().environment(model)))
        panel.contentView = host
        panel.onEscape = { [weak self] in self?.closeTop() }
        MenuBarHotKey.onJoin = { [weak self] in self?.joinTop() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        observe()
        update()
    }

    private func observe() {
        withObservationTracking {
            _ = model.meetingAlerts
            _ = model.settings.appearance
        } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.update(); self?.observe() } }
        }
    }

    private func update() {
        let list = model.meetingAlerts
        // The Join key is on only while a Join notification is really on screen.
        guard !list.isEmpty, let screen = NSScreen.main ?? NSScreen.screens.first else {
            MenuBarHotKey.setJoinShows(false)
            panel.orderOut(nil)
            return
        }
        MenuBarHotKey.setJoinShows(list.contains(where: \.canJoin))
        panel.appearance = NSAppearance(named: model.isPaper ? .aqua : .darkAqua)
        // More notifications than fit under the menu bar: the stack scrolls inside the screen's height.
        host.rootView = AnyView(MeetingAlertStack(maxHeight: screen.visibleFrame.height).environment(model))
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        let x = screen.frame.maxX - Self.edge - MeetingAlertStack.width - Self.shadowSide
        panel.setFrame(NSRect(x: x, y: screen.visibleFrame.maxY - size.height, width: size.width, height: size.height), display: true)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    /// The Join key: the call of the top Join notification.
    private func joinTop() {
        guard let a = model.meetingAlerts.first(where: \.canJoin) else { return }
        model.joinMeetingAlert(a)
    }

    /// Esc, once a click made the panel key: closes the top notification.
    private func closeTop() {
        guard let a = model.meetingAlerts.first else { return }
        model.closeMeetingAlert(a)
    }
}

/// Takes key only when clicked (for Esc), and never activates Horion.
private final class AlertWindow: NSPanel {
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
}

/// A click on a notification works at once, also while another app is in front.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The notifications, the soonest call on top, 8 apart.
struct MeetingAlertStack: View {
    static let width: CGFloat = 440
    @Environment(AppModel.self) private var model
    /// Snapshots only: these instead of the model's.
    var preview: [MeetingAlert]?
    /// The height the panel may take (the screen under the menu bar); taller stacks scroll.
    var maxHeight: CGFloat = .infinity
    /// One notification: 12 padding, an 18 title and a 14 meta line, 12 padding. They are 8 apart.
    static let cardHeight: CGFloat = 56, gap: CGFloat = 8

    var body: some View {
        let list = preview ?? model.meetingAlerts
        // The Join key's cap shows on the top Join notification only.
        let keyOn = list.first(where: \.canJoin)?.id
        let cards = VStack(spacing: Self.gap) {
            ForEach(list) { a in
                MeetingAlertView(alert: a, showsKey: a.id == keyOn)
                    .transition(.opacity.combined(with: .offset(x: 12)))
            }
        }
        .frame(width: Self.width)
        .padding(.top, MeetingAlertPanel.top)
        .padding(.horizontal, MeetingAlertPanel.shadowSide)
        .padding(.bottom, MeetingAlertPanel.shadowBottom)
        let tall = CGFloat(list.count) * (Self.cardHeight + Self.gap) - Self.gap + MeetingAlertPanel.top + MeetingAlertPanel.shadowBottom
        Group {
            if tall > maxHeight {
                ScrollView(.vertical) { cards }.scrollIndicators(.never).frame(height: maxHeight)
            } else {
                cards
            }
        }
        .animation(Motion.slow, value: list.map(\.id))
        .environment(\.colorScheme, model.isPaper ? .light : .dark)
        .shade(.window)
    }
}

/// One notification (`.al`): the 3 pt calendar bar, title and meta, then Join (from 5 min before) and ✕.
/// Earlier, without Join, a click on the text opens the event.
struct MeetingAlertView: View {
    @Environment(AppModel.self) private var model
    let alert: MeetingAlert
    var showsKey = false

    var body: some View {
        let e = alert.event
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: Radius.bar).fill(Theme.calendarBar(model.calendarColorHex(of: e)))
                .frame(width: 3).padding(.vertical, 2).padding(.trailing, 4)
            if alert.canJoin {
                text
                MeetingJoinButton(alert: alert, showsKey: showsKey)
            } else {
                Button { model.openMeetingAlert(alert) } label: { text.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .help("Open in Horion")
            }
            MeetingCloseButton { model.closeMeetingAlert(alert) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Radius.surface).fill(Theme.pop))
        .overlay(RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Theme.hairStrong, lineWidth: 1))
        .popShadow()
    }

    private var text: some View {
        let e = alert.event
        var tail = " \u{00B7} " + model.fmt.timeRange(e.start, e.end)
        if !alert.canJoin { tail += " \u{00B7} " + (alert.call.kind == .other ? "Call" : alert.call.name) }
        if e.status == .needsAction { tail += " \u{00B7} not answered" }
        let countdown = Text(MeetingAlerts.countdown(e, now: model.now))
            .font(alert.canJoin ? .smallTabMedium : .smallTab)
            .foregroundStyle(alert.canJoin ? Theme.live : Theme.fg2)
        return VStack(alignment: .leading, spacing: 0) {
            Text(e.title.isEmpty ? "No title" : e.title).font(.textSemibold).foregroundStyle(Theme.fg)
                .lineLimit(1).truncationMode(.tail).frame(height: 18)
            (countdown + Text(tail).font(.smallTab).foregroundStyle(Theme.fg2))
                .lineLimit(1).truncationMode(.tail).frame(height: 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The Primary Join button: the call's logo, "Join Google Meet", and on the top notification the Join key's cap.
private struct MeetingJoinButton: View {
    @Environment(AppModel.self) private var model
    let alert: MeetingAlert
    let showsKey: Bool
    @State private var hover = false

    var body: some View {
        let call = alert.call
        let key = model.settings.joinShortcut
        Button { model.joinMeetingAlert(alert) } label: {
            HStack(spacing: 7) {
                CallLogo(kind: call.kind, size: 15, glyphColor: Theme.onAct)
                Text(call.kind == .other ? "Join call" : "Join \(call.name)").font(.textSemibold).tracking(TypeTrack.text)
                if showsKey && key.on { Keycap(text: key.display, onAct: true) }
            }
            .buttonFace(.primary, hot: hover)
        }
        .buttonStyle(PressStyle(scale: 0.97))
        .onHover { hover = $0 }
        .animation(Motion.fast, value: hover)
        .fixedSize()
    }
}

/// The ghost ✕: 26 pt, radius 7, fg3; on hover the Window hover fill and fg1.
private struct MeetingCloseButton: View {
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            PanelIcon(name: .x, size: 14, color: hover ? Theme.fg : Theme.fg3)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: Radius.inner).fill(hover ? ShadeColors.of(.window).hover : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .animation(Motion.fast, value: hover)
        .help("Close")
        .accessibilityLabel("Close notification")
    }
}
