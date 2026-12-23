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
        for (name, on) in [(NSWorkspace.screensDidSleepNotification, false), (NSWorkspace.screensDidWakeNotification, true)] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let model = self?.model else { return }
                    if on { model.screenCameOn(at: Date()) } else { model.screenWentOff(at: Date()) }
                    model.refreshMeetingAlerts()
                }
            }
        }
        observe()
        update()
    }

    private func observe() {
        withObservationTracking {
            _ = model.meetingAlerts
            _ = model.alertState.showsAll
            _ = model.isPaper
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
        // Measured from the window itself, so the notification ends `edge` from the screen whatever the content's width is.
        let x = screen.visibleFrame.maxX - Self.edge + Self.shadowSide - size.width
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

/// The notifications, the calls to join on top, then the soonest, 8 apart. More than four: three and a row for the rest.
struct MeetingAlertStack: View {
    static let width: CGFloat = 340
    @Environment(AppModel.self) private var model
    /// Snapshots only: these instead of the model's.
    var preview: [MeetingAlert]?
    /// The height the panel may take (the screen under the menu bar); taller stacks scroll.
    var maxHeight: CGFloat = .infinity
    /// One notification: 12 padding, an 18 title and a 14 meta line, 12 padding. They are 8 apart.
    static let cardHeight: CGFloat = 56, gap: CGFloat = 8
    /// The answers of an invitation: 8 and a 28 button.
    static let answersHeight: CGFloat = 36
    private static let few = 3

    var body: some View {
        let all = preview ?? model.meetingAlerts
        let few = max(Self.few, all.filter(\.canJoin).count)
        let list = model.alertState.showsAll || all.count <= few + 1 ? all : Array(all.prefix(few))
        // The Join key's cap shows on the top Join notification only.
        let keyOn = list.first(where: \.canJoin)?.id
        let cards = VStack(spacing: Self.gap) {
            ForEach(list) { a in
                MeetingAlertView(alert: a, showsKey: a.id == keyOn)
                    .transition(.opacity.combined(with: .offset(x: 12)))
            }
            if list.count < all.count { MoreAlertsButton(count: all.count - list.count) }
        }
        .frame(width: Self.width)
        .padding(.top, MeetingAlertPanel.top)
        .padding(.horizontal, MeetingAlertPanel.shadowSide)
        .padding(.bottom, MeetingAlertPanel.shadowBottom)
        let tall = CGFloat(min(list.count + 1, all.count)) * (Self.cardHeight + Self.gap) - Self.gap + MeetingAlertPanel.top + MeetingAlertPanel.shadowBottom
            + CGFloat(list.filter(\.isInvitation).count) * Self.answersHeight
        Group {
            if tall > maxHeight {
                ScrollView(.vertical) { cards }.scrollIndicators(.never).frame(height: maxHeight)
            } else {
                cards
            }
        }
        .animation(Motion.base, value: list.map(\.id))
        .environment(\.colorScheme, model.isPaper ? .light : .dark)
        .shade(.raised)
    }
}

private extension View {
    func alertSurface() -> some View {
        background(RoundedRectangle(cornerRadius: Radius.surface).fill(Theme.raised))
            .overlay(RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Theme.floatEdge, lineWidth: 0.5))
            .popShadow()
    }
}

/// "2 more": shows the rest of the notifications.
private struct MoreAlertsButton: View {
    @Environment(AppModel.self) private var model
    let count: Int
    var body: some View {
        Button { model.alertState.showsAll = true } label: {
            Text("\(count) more").font(.textMedium).foregroundStyle(Theme.fg2)
                .frame(maxWidth: .infinity).padding(.vertical, Space.s).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .alertSurface()
    }
}

/// One notification: the event's dot, title and meta, then ✕ and Join (from 5 min before), the main button on the right.
/// Without Join (an earlier reminder, or no call), a click on the text opens the event.
struct MeetingAlertView: View {
    @Environment(AppModel.self) private var model
    let alert: MeetingAlert
    var showsKey = false

    var body: some View {
        VStack(spacing: Space.s) {
            row
            if alert.isInvitation { InvitationAnswers(event: alert.event) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
        .alertSurface()
    }

    private var row: some View {
        let e = alert.event
        return HStack(spacing: 8) {
            Circle().fill(Theme.calendarMark(model.hexColor(of: e))).frame(width: Dim.dot, height: Dim.dot)
                .frame(maxHeight: .infinity, alignment: .top).padding(.top, 5)
            if alert.canJoin {
                text
            } else {
                Button { model.openMeetingAlert(alert) } label: { text.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .help("Open in Horion")
            }
            MeetingCloseButton { model.closeMeetingAlert(alert) }
            if alert.canJoin, let call = alert.call { MeetingJoinButton(alert: alert, call: call, showsKey: showsKey) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// "Tomorrow, 15:00–16:00 · from Lea" for an invitation, else the countdown and what follows.
    private var meta: Text {
        guard !alert.isInvitation else {
            let from = alert.event.organizer.map { " \u{00B7} from \(model.displayed($0).label)" } ?? ""
            return Text(model.invitationTime(alert.event) + from).font(.smallTab).foregroundStyle(Theme.fg2)
        }
        let e = alert.event
        // Beside Join there is room for the start only; when it ends does not matter now.
        var tail = " \u{00B7} " + (e.isAllDay ? "all day" : alert.canJoin ? model.fmt.time(e.start) : model.fmt.timeRange(e.start, e.end))
        if !alert.canJoin {
            if let call = alert.call { tail += " \u{00B7} " + (call.kind == .other ? "Call" : call.name) }
            else if let place = e.location.split(whereSeparator: \.isNewline).first, !place.contains("://") { tail += " \u{00B7} \(place)" }
            if e.status == .needsAction { tail += " \u{00B7} not answered" }
        }
        let countdown = Text(MeetingAlerts.countdown(e, now: model.now, calendar: model.math.calendar))
            .font(alert.canJoin ? .smallTabMedium : .smallTab)
            .foregroundStyle(alert.canJoin ? Theme.live : Theme.fg2)
        return countdown + Text(tail).font(.smallTab).foregroundStyle(Theme.fg2)
    }

    private var text: some View {
        let e = alert.event
        return VStack(alignment: .leading, spacing: 0) {
            Text(e.title.isEmpty ? "(No title)" : e.title).font(.textSemibold).foregroundStyle(Theme.fg)
                .lineLimit(1).truncationMode(.tail).frame(height: 18)
            meta
                .lineLimit(1).truncationMode(.tail).frame(height: 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The Primary Join button: the call's logo, "Join", and on the top notification the Join key's cap.
private struct MeetingJoinButton: View {
    @Environment(AppModel.self) private var model
    let alert: MeetingAlert
    let call: CallLink
    let showsKey: Bool
    @State private var hover = false

    var body: some View {
        let key = model.settings.joinShortcut
        Button { model.joinMeetingAlert(alert) } label: {
            HStack(spacing: 7) {
                CallLogo(kind: call.kind, size: 15, glyphColor: Theme.onKey)
                Text("Join").font(.textSemibold).tracking(TypeTrack.text)
                if showsKey && key.on { Keycap(text: key.display, onAct: true) }
            }
            .buttonFace(.primary, hot: hover)
        }
        .buttonStyle(PressStyle(scale: 0.97))
        .onHover { hover = $0 }
        .animation(Motion.fast, value: hover)
        .fixedSize()
        .help(call.kind == .other ? "Join call" : "Join \(call.name)")
    }
}

/// The ghost ✕.
private struct MeetingCloseButton: View {
    let action: () -> Void
    var body: some View {
        PanelIconButton(icon: .x, action: action)
            .help("Close")
            .accessibilityLabel("Close notification")
    }
}
