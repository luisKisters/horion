import Foundation
import HorionKit

/// Which calendars show: the ones hidden by hand, the ones two accounts share, and the calendars of this Mac.
extension AppModel {
    var composite: CompositeStore? { store as? CompositeStore }

    /// Saved in the settings. Reloads like a store change: a hidden Google calendar no longer hides EventKit copies of its events.
    func toggleCalendar(_ id: String) {
        let shows = hiddenCalendars.contains(id)
        settings.calendarShown[id] = shows
        for c in composite?.sameCalendars[id] ?? [] { settings.calendarShown[c.id] = shows }
        storeChanged()
    }

    /// Hidden by hand or by default. A calendar that two accounts have shows when either copy does.
    var calendarsToHide: Set<String> {
        var hidden = settings.hiddenCalendars(in: store.allCalendars)
        for (id, copies) in composite?.sameCalendars ?? [:] where settings.hiddenCalendars(in: copies).count < copies.count { hidden.remove(id) }
        return hidden
    }

    var macStore: CalendarStore { composite?.base ?? store }

    /// Horion comes to the front: the permission may have changed in System Settings, and macOS does not say so.
    func rereadCalendarAccess() {
        guard macStore.authorization != macAccess else { return }
        macAccess = macStore.authorization
        macStore.refresh()
    }

    var usesMacCalendars: Bool { settings.macCalendars ?? true }

    /// Once per user: who used Horion before or already sees the calendars of this Mac keeps them, for a new user they are an extra in Settings.
    /// Decided before onboarding can ask for the permission.
    func decideMacCalendars() {
        guard let composite else { return }
        if settings.macCalendars == nil {
            // the permission alone is not enough: macOS can forget it when a new build of the app is installed
            let usedBefore = !options.demo && (UserDefaults.standard.object(forKey: AppSettings.key) != nil || UserDefaults.standard.bool(forKey: LegacyMigration.usedKey)) || !services.google.tokens.emails().isEmpty
            settings.macCalendars = usedBefore || composite.base.authorization == .authorized
        }
        composite.showsBase = usesMacCalendars
    }

    func setMacCalendars(_ on: Bool) {
        settings.macCalendars = on
        composite?.showsBase = on
        if on { services.onboarding.welcomes = false; services.onboarding.prefersGoogle = false }
        storeChanged()
        guard on, let base = composite?.base, base.authorization != .authorized else { return }
        if base.authorization == .notDetermined { requestAccess() } else if !options.isHeadless { openPrivacySettings() }
    }

    /// The calendars of this Mac are on but Horion may not see them.
    var macCalendarsBlocked: Bool { usesMacCalendars && composite.map { $0.base.authorization != .authorized } == true }
}

extension AppModel {
    /// Calendars whose events are not on my own day: hidden ones, and other people's busy times.
    var notMine: Set<String> { hiddenCalendars.union(store.allCalendars.filter(\.isBusyOnly).map(\.id)) }

    func isWritable(_ e: CalendarEvent) -> Bool {
        if e.ownerEmail != nil { return false }
        return calendarInfo(e.calendarID)?.isWritable ?? true
    }
}
