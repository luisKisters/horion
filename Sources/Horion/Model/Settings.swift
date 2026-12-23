import Foundation
import HorionKit

enum AppearanceSetting: String, Codable, CaseIterable, Identifiable {
    /// `auto` follows the look of macOS.
    case auto = "System", dark = "Dark", light = "Light"
    var id: String { rawValue }

    /// An unknown value follows macOS.
    init(from decoder: Decoder) throws {
        self = try AppearanceSetting(rawValue: decoder.singleValueContainer().decode(String.self)) ?? .auto
    }
}

/// What the menu bar item shows.
enum MenuBarDisplay: String, Codable, CaseIterable, Identifiable {
    case titleAndCountdown, countdown, icon
    var id: String { rawValue }
}

struct AppSettings: Codable, Equatable {
    var appearance: AppearanceSetting = .auto
    /// New events last this long: 30, 45 or 60 minutes.
    var defaultDurationMinutes = 60
    var showDeclined = true
    var defaultCalendarID: String?
    var showWeekNumbers = false
    /// 1 = Sunday, 2 = Monday; nil follows Language and Region.
    var firstWeekday: Int?
    /// Week view and every number of days but one leave Saturday and Sunday out.
    var hideWeekends = false
    /// A second time zone beside the hours, by its identifier; nil shows none.
    var secondTimeZone: String?
    var menuBarDisplay: MenuBarDisplay = .titleAndCountdown
    /// Points per hour set by zooming the hour gutter; nil fits the period's events into the grid.
    var hourHeight: Double?
    /// From any app: open or close the menu bar menu, and show or hide the window.
    var menuShortcut = GlobalShortcut.menuDefault
    var appShortcut = GlobalShortcut.appDefault
    /// From any app, while a Join notification shows: join the top one's call.
    var joinShortcut = GlobalShortcut.joinDefault
    /// The events whose reminders show a notification.
    var remindsOf = RemindsOf.all
    /// Also a Join notification 1 min before a call when no reminder is that close.
    var notifyOneMinuteBefore = true
    /// A new invitation shows once as a notification, with Yes, Maybe and No.
    var showsInvitations = true
    /// Calendars shown or hidden by hand, by calendar id. A calendar without an entry follows its default (Google: hidden when unticked).
    var calendarShown: [String: Bool] = [:]

    /// The calendars of this Mac (iCloud and others) show too. Nil until the first launch decides it (`decideMacCalendars`).
    var macCalendars: Bool?

    static let durationChoices = [30, 45, 60]

    enum RemindsOf: String, Codable { case all, calls, nothing }
    private enum OldKeys: String, CodingKey { case meetingNotifications }

    init() {}

    /// Missing keys decode to their defaults, so settings saved by an older build keep loading.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        appearance = try c.decodeIfPresent(AppearanceSetting.self, forKey: .appearance) ?? d.appearance
        defaultDurationMinutes = try c.decodeIfPresent(Int.self, forKey: .defaultDurationMinutes) ?? d.defaultDurationMinutes
        showDeclined = try c.decodeIfPresent(Bool.self, forKey: .showDeclined) ?? d.showDeclined
        defaultCalendarID = try c.decodeIfPresent(String.self, forKey: .defaultCalendarID)
        showWeekNumbers = try c.decodeIfPresent(Bool.self, forKey: .showWeekNumbers) ?? d.showWeekNumbers
        firstWeekday = try? c.decodeIfPresent(Int.self, forKey: .firstWeekday)
        hideWeekends = try c.decodeIfPresent(Bool.self, forKey: .hideWeekends) ?? d.hideWeekends
        secondTimeZone = try? c.decodeIfPresent(String.self, forKey: .secondTimeZone)
        menuBarDisplay = (try? c.decodeIfPresent(MenuBarDisplay.self, forKey: .menuBarDisplay)) ?? d.menuBarDisplay
        hourHeight = try c.decodeIfPresent(Double.self, forKey: .hourHeight)
        (menuShortcut, appShortcut) = GlobalShortcut.migrate(menu: try? c.decodeIfPresent(GlobalShortcut.self, forKey: .menuShortcut),
                                                             app: try? c.decodeIfPresent(GlobalShortcut.self, forKey: .appShortcut))
        joinShortcut = (try? c.decodeIfPresent(GlobalShortcut.self, forKey: .joinShortcut)) ?? d.joinShortcut
        // A menu or app key saved as ⌃⌘J before Join existed keeps it: Join starts off, so Settings shows it and it can be re-recorded.
        if [menuShortcut, appShortcut].contains(where: { $0.on && $0.sameKeys(joinShortcut) }) { joinShortcut.on = false }
        // before, one switch for calls only: off stays off
        let old = try? decoder.container(keyedBy: OldKeys.self).decodeIfPresent(Bool.self, forKey: .meetingNotifications)
        remindsOf = (try? c.decodeIfPresent(RemindsOf.self, forKey: .remindsOf)) ?? (old == false ? .nothing : d.remindsOf)
        notifyOneMinuteBefore = try c.decodeIfPresent(Bool.self, forKey: .notifyOneMinuteBefore) ?? d.notifyOneMinuteBefore
        showsInvitations = try c.decodeIfPresent(Bool.self, forKey: .showsInvitations) ?? d.showsInvitations
        calendarShown = (try? c.decodeIfPresent([String: Bool].self, forKey: .calendarShown)) ?? d.calendarShown
        macCalendars = try? c.decodeIfPresent(Bool.self, forKey: .macCalendars)
    }

    /// The calendars of `calendars` that are hidden: the choice made by hand, else the calendar's default.
    func hiddenCalendars(in calendars: [CalendarInfo]) -> Set<String> {
        Set(calendars.filter { !(calendarShown[$0.id] ?? $0.isVisibleByDefault) }.map(\.id))
    }

    static let key = "horion.settings.v2"
    static func load() -> AppSettings {
        guard let d = UserDefaults.standard.data(forKey: key) else { return AppSettings() }
        do { return try JSONDecoder().decode(AppSettings.self, from: d) } catch { Log.error(.settings, "settings unreadable, defaults used", .error(error)); return AppSettings() }
    }
    func save() {
        do { UserDefaults.standard.set(try JSONEncoder().encode(self), forKey: Self.key) } catch { Log.error(.settings, "settings not saved", .error(error)) }
    }
}
