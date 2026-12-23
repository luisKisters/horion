import AppKit
import Observation

/// What time it is. `now` moves once a minute; after sleep, or when the Mac's clock or day changes, at once.
@MainActor @Observable
final class AppClock {
    private(set) var now: Date
    /// Called after `now` moved.
    @ObservationIgnored var onMinute: (() -> Void)?
    /// `--now`: the time Horion was started at, as far as it knows.
    @ObservationIgnored private let pinned: Date?
    @ObservationIgnored private let boot = Date()
    @ObservationIgnored private var timer: Timer?
    /// The period that showed today a minute ago.
    @ObservationIgnored var todaysPeriod: String?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(pinned: Date?) { self.pinned = pinned; now = pinned ?? Date() }

    /// The time to the second.
    var time: Date { pinned?.addingTimeInterval(Date().timeIntervalSince(boot)) ?? Date() }

    func set(_ d: Date) { now = d; onMinute?() }

    func start(zoneChanged: @escaping @MainActor () -> Void, localeChanged: @escaping @MainActor () -> Void,
               cameToFront: @escaping @MainActor () -> Void) {
        let t = Timer(timeInterval: 20, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        timer = t
        t.fireDate = nextLook
        RunLoop.main.add(t, forMode: .common)      // keeps firing while a menu or the menu bar popover tracks events
        func on(_ name: Notification.Name, in center: NotificationCenter = .default, _ run: @escaping @MainActor () -> Void) {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { run() } })
        }
        // After sleep the timer may be minutes late, and the clock or day can jump: re-read the time right away.
        let tick = { @MainActor [weak self] () -> Void in self?.tick() }
        on(NSWorkspace.didWakeNotification, in: NSWorkspace.shared.notificationCenter, tick)
        on(.NSSystemClockDidChange, tick)
        on(.NSCalendarDayChanged, tick)
        on(.NSSystemTimeZoneDidChange, zoneChanged)
        on(NSLocale.currentLocaleDidChangeNotification, localeChanged)
        on(NSApplication.didBecomeActiveNotification, cameToFront)
    }

    /// Every 20 s and on the full minute: a meeting starts then, and not up to 20 s later.
    private var nextLook: Date { Date().addingTimeInterval(20.02 - time.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 20)) }

    private func tick() {
        timer?.fireDate = nextLook      // after sleep or a changed clock it would stay beside the minute
        let minute = { (d: Date) in (d.timeIntervalSinceReferenceDate / 60).rounded(.down) }
        let n = time
        if minute(n) != minute(now) { set(n) }
    }
}

extension AppModel {
    /// The calendar still stands where today was a minute ago, and today has left it: it shows the new day as soon as nothing is open,
    /// at midnight or after a night asleep. A period you went to yourself stays.
    func followToday() {
        if isCurrentPeriodToday { clock.todaysPeriod = periodID; return }
        guard clock.todaysPeriod == periodID else { clock.todaysPeriod = nil; return }
        guard column == .agenda, gridCursor == nil, overlay == nil, press == nil, visibleDayList == nil, !gridScroll.moving else { return }
        go(to: now)
        clock.todaysPeriod = periodID
    }
}
