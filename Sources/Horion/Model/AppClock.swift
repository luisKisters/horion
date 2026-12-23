import AppKit
import Observation

/// What time it is. `now` moves once a minute; after sleep, or when the Mac's clock, day or time zone changes, at once.
@MainActor @Observable
final class AppClock {
    private(set) var now: Date
    /// Called after `now` moved.
    @ObservationIgnored var onMinute: (() -> Void)?
    /// `--now`: the time Horion was started at, as far as it knows.
    @ObservationIgnored private let pinned: Date?
    @ObservationIgnored private let boot = Date()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(pinned: Date?) { self.pinned = pinned; now = pinned ?? Date() }

    /// The time to the second.
    var time: Date { pinned?.addingTimeInterval(Date().timeIntervalSince(boot)) ?? Date() }

    func set(_ d: Date) { now = d; onMinute?() }

    func start(zoneChanged: @escaping @MainActor () -> Void, localeChanged: @escaping @MainActor () -> Void) {
        let t = Timer(timeInterval: 20, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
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
    }

    private func tick() {
        let minute = { (d: Date) in (d.timeIntervalSinceReferenceDate / 60).rounded(.down) }
        let n = time
        if minute(n) != minute(now) { set(n) }
    }
}
