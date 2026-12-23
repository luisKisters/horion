import Foundation
import AppKit
import SwiftUI
import Observation
import HorionKit

/// Main-thread delayed call on a common-mode Timer. (GCD `asyncAfter` on the main queue cannot run while the the harness and tests
/// pump a nested run loop from inside a main-queue block, and a Timer also keeps firing while menus track events.)
@MainActor
func after(_ delay: TimeInterval, _ block: @escaping @MainActor () -> Void) {
    let t = Timer(timeInterval: delay, repeats: false) { _ in MainActor.assumeIsolated { block() } }
    RunLoop.main.add(t, forMode: .common)
}

/// Everything the views bind to. Derived data (layouts, month cells, upcoming) is computed in `reload()`
/// and never inside a view body.
@MainActor @Observable
final class AppModel {
    // MARK: Environment
    let store: CalendarStore
    let options: LaunchOptions
    private let persist: Bool
    private(set) var math: CalendarMath
    /// macOS shows its light look (the app delegate keeps it up to date).
    var systemIsLight = false
    var settings: AppSettings { didSet { settingsChanged(old: oldValue) } }
    var fmt: Fmt { Fmt(math: math, use24h: use24h) }
    /// From the system locale; demo mode pins 24-hour time (and a Monday week start) so snapshots are deterministic.
    var use24h: Bool

    // MARK: Time
    let clock: AppClock
    var now: Date { clock.now }

    // MARK: Meeting notifications (design/mockup-v23)
    /// On screen now, the soonest call first. Drawn by `MeetingAlertPanel` (the app only, never headless).
    private(set) var meetingAlerts: [MeetingAlert] = []
    /// The events with a call in the upcoming window, from `refreshUpcoming`.
    @ObservationIgnored private var callEvents: [CalendarEvent] = []
    /// Per `MeetingAlerts.key(of:)`: when it was closed. `.distantFuture`: joined, never again.
    @ObservationIgnored private var closedAlerts: [String: Date] = [:]
    /// Fires at the next reminder, the start of Join, or when a notification goes away.
    @ObservationIgnored private var alertTimer: Timer?

    // MARK: Navigation
    var anchor: Date
    var viewMode: ViewMode = .week
    var leftAligned = false

    // MARK: Visibility
    private(set) var hiddenCalendars: Set<String> = []
    var shownTeammates: [Teammate] = []

    // MARK: Selection
    /// What the column shows. The one place that says which event is open; `columnChanged` settles what was there.
    var column = ColumnMode.agenda { didSet { columnChanged(from: oldValue) } }
    /// Selecting anything else settles the draft, so a draft is always the selected event. Nil closes the event, not a search.
    var selectedEventID: String? {
        get { if case .event(let id) = column { id } else { nil } }
        set { if let newValue { column = .event(newValue) } else if case .event = column { column = .agenda } }
    }
    /// Where the arrow keys and a click on empty grid are. The grid draws it; an open event or the search takes it away.
    var gridCursor: GridCursor?
    var focusTitleTick = 0
    var titleFocusPending = false
    @ObservationIgnored var titleRequest = 0
    /// Keys wait for a field that was asked for (`KeyWait.swift`).
    @ObservationIgnored var keyWait: KeyWait?

    // MARK: Chrome
    var rightColumnVisible = true
    /// The recurring-delete dialog's "send the guests a cancellation email" switch; reset each time the dialog opens.
    var deleteNotify = true
    /// The recurring-delete and recurring-edit dialogs' focused button (filled, takes Return); starts on "This event" each time one opens.
    var spanChoice: SpanChoice = .this
    /// `spanChoices(_:)` for the open recurring dialog; cleared whenever the overlay changes.
    @ObservationIgnored var spanChoicesCache: (id: String, choices: [SpanChoice])?
    var overlay: Overlay? {
        didSet {
            if overlay != oldValue { spanChoicesCache = nil }
            if overlay == .settings { resignTextFocus() }      // its keys must not go into the field under it
            // The palette fades out over 260 ms; its text field must not keep the keyboard meanwhile.
            if oldValue == .command && overlay != .command { searchText = chromeState.columnQuery.trimmingCharacters(in: .whitespaces) }
            // The recurring-edit dialog closed without a choice (Esc, the scrim): the held change goes, the event is back where it was.
            if case .editRecurring? = oldValue, overlay != oldValue, edits.recurringEdit != nil { edits.recurringEdit = nil; storeChanged() }
            if overlay == nil && panelState.inviteAsked { returnToDraft() }
            if overlay == nil && oldValue != nil {
                keyWait = nil
                // Submitting with Return re-focuses the field after the action returns, so resign now and again once the event is done.
                resignTextFocus()
                for d in [0.02, 0.08] { after(d) { [weak self] in if self?.overlay == nil, self?.column != .search { self?.resignTextFocus() } } }
                if column == .search { focusColumnSearch() }     // the search goes on under the menu
            }
        }
    }
    var searchText = "" { didSet { if searchText != oldValue { runSearch() } } }
    struct ToastState: Equatable { var id = UUID(); var text: String; var undo = false }
    var toast: ToastState?
    var scrollToHourTick = 0

    // MARK: Area state (each area owns its struct and file)
    /// Everything edited and not in the store yet, undo, and every write to the store.
    let edits: EditSession
    var draft: CalendarEvent? { edits.draft }
    /// Setting nil settles the draft (kept with a title, dropped without).
    var draftEventID: String? {
        get { draft?.id }
        set { if newValue == nil { settleDraft() } }
    }
    var gridState = GridState()
    var chromeState = ChromeState()
    var panelState = PanelState()
    let panelMenus = PanelMenuState()
    /// Contacts and Google (v4 Phase 8): logic in Services/ and Model/ServicesModel.swift.
    let services: Services
    /// Bumped on every store change, for observers that read the store directly (the menu bar item).
    private(set) var storeVersion = 0

    // MARK: Derived (cached)
    var palettes: [PaletteKey: EventPalette] = [:]
    var visibleStart: Date
    var miniMonth: Date
    var miniBand: ClosedRange<Date>?
    var visibleDays: [Date] = []
    var layout: RangeLayout = .empty
    /// The endless row of days the week and day view stand on (Model/GridScroll.swift, GridDays.swift).
    private(set) var strip: DayStrip
    let gridScroll = GridScroll()
    let gridDays = KeptLayouts<DayLayout>()
    let gridWeeks = KeptLayouts<MonthWeek>()
    var stripAllDay = StripAllDay()
    @ObservationIgnored private var stripMode: ViewMode?
    var flatTimed: [PlacedEvent] = []
    private(set) var upcoming: UpcomingSummary
    private(set) var searchGroups: [SearchGroup] = []
    private(set) var layoutGeneration = 0
    /// What the days show changed (not only which days are on screen): the key of `gridDays`.
    private(set) var dayGeneration = 0
    /// Days side by side. Apart from `visibleDays`, so that a scroll does not touch the views that need only the number.
    private(set) var dayCount = 7
    /// Every loaded event. Views and keys read events here (or with `shownEvents`), never from the store.
    let index: EventIndex
    /// An event opened from outside the loaded days.
    @ObservationIgnored private var opened: CalendarEvent?
    private(set) var reloadCount = 0
    private(set) var authState: StoreAuthorization = .authorized

    // MARK: Interaction
    var dragPreview: DragPreview?
    var gridGeometry = GridGeometry(dayWidth: 180, hourHeight: 48, dayCount: 7) {
        // The overlap layout works in points: lay the days out again when the columns change width.
        didSet { if abs(gridGeometry.blockWidth - oldValue.blockWidth) >= 1 { reload() } }
    }
    /// Frame of the scrolling grid in window coordinates (top-left origin) and its scroll offset. Published by the view.
    var gridViewport = CGRect.zero
    var gridScrollY: CGFloat = 0
    var press: GridPress?
    var lastClick: (time: TimeInterval, day: Date, minute: Int, id: String?)?

    init(store: CalendarStore, options: LaunchOptions, persist: Bool = true, services: Services? = nil) {
        self.store = store
        self.options = options
        edits = EditSession(store: store)
        self.services = services ?? Services.make(options)
        // The demo (the v4 fixture) is fixed (46 pt hours, pinned clock): it never reads or writes the user's settings.
        let persist = persist && !options.demo
        self.persist = persist
        var s = persist ? AppSettings.load() : AppSettings()
        if options.demo { s.appearance = .dark; s.hourHeight = options.fixture == .v11 ? DemoDataV11.hourHeight : DemoDataV4.hourHeight }      // the mockups' H: 46 (v4), 44 (v11)
        settings = s
        systemIsLight = persist && UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == nil      // until the delegate watches it
        let m = Self.math(s, demo: options.demo)
        use24h = options.demo || Fmt.uses24h()
        math = m
        index = EventIndex(store: store, math: m)
        clock = AppClock(pinned: options.now)
        let n = clock.now
        anchor = m.startOfDay(n)
        visibleStart = m.startOfWeek(n)
        strip = DayStrip(math: m)
        miniMonth = m.startOfMonth(n)
        upcoming = UpcomingSummary(next: nil, sections: [])
        authState = store.authorization
        shownAccounts = store.accounts
        store.onChange = { [weak self] in self?.storeNoticed() }
        index.onChange = { [weak self] in self?.eventsChanged() }
        panelMenus.onClose = { [weak self] m in if m == .repeats { self?.writeHeldRule() } }
        updateHiddenCalendars()
        gridScroll.onMove = { [weak self] in self?.stripMoved() }
        wireServices()
        reload()
        refreshUpcoming()
        clock.onMinute = { [weak self] in self?.refreshUpcoming() }
        if !options.freezeClock { clock.start(zoneChanged: { [weak self] in self?.timeZoneChanged() }, localeChanged: { [weak self] in self?.localeChanged() }) }
    }

    func localeChanged() {      // Language and Region, or the week start in Settings
        if !options.demo { use24h = Fmt.uses24h() }
        use(Self.math(settings, demo: options.demo))
    }

    /// Other calendar maths: a first weekday, or a time zone, which moves every day's start.
    func use(_ new: CalendarMath) {
        let old = math
        if new.timeZone != old.timeZone {
            opened = (selectedEvent ?? opened).map { new.keepingDay($0, from: old) }      // it may be outside the days that are read again
            keepDays(from: old, in: new)
            store.timeZoneChanged(to: new.timeZone)
        }
        math = new; index.reset(new)
        eventsChanged()
    }

    func setNow(_ d: Date) { clock.set(d) }

    // MARK: Store reload

    /// After our own write (`near`: the written event), or a change of accounts or hidden calendars: the view is read again now.
    func storeChanged(near event: CalendarEvent? = nil) {
        readStoreState()
        index.written(near: ([event].compactMap { $0 } + [selectedEvent].compactMap { $0 }).map { DateInterval(start: $0.start, end: $0.end) })
        eventsChanged()
    }

    /// After a write that is not followed by `storeChanged()`: an in-memory store has said so itself by now.
    func wrote(_ event: CalendarEvent? = nil) { if store.readsInBackground { storeChanged(near: event) } }

    /// The store says something changed. A sync says so many times in a row: one background read per turn of the run loop.
    private func storeNoticed() {
        guard store.readsInBackground else { storeChanged(); return }
        guard !noticed else { return }
        noticed = true
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.noticed = false
                let accounts = self.shownAccounts, access = self.authState
                self.readStoreState()
                // names, colours, access: on screen at once. Events: when the index has read them
                if accounts != self.shownAccounts || access != self.authState { self.eventsChanged() }
                self.storeVersion += 1      // what reads the store itself, also outside the loaded days (open invitations)
                self.index.storeChanged()
            }
        }
    }
    @ObservationIgnored private var noticed = false
    @ObservationIgnored private var shownAccounts: [CalendarAccount] = []

    private func readStoreState() {
        authState = store.authorization
        palettes.removeAll()
        shownAccounts = store.accounts
        services.google.refreshInfo()
        updateHiddenCalendars()
    }

    /// The loaded events changed: everything drawn from them again.
    private func eventsChanged() {
        storeVersion += 1
        reload()
        refreshUpcoming()
        if !searchText.isEmpty { runSearch() }
    }

    /// Recompute everything derived from (range, mode, hidden calendars, teammates, settings, store).
    /// `moved`: only the period is another one; the laid out days stay.
    func reload(moved: Bool = false) {
        reloadCount += 1
        layoutGeneration += 1
        if !moved { dayGeneration += 1 }
        let oldStrip = strip, month = viewMode == .month
        strip = DayStrip(math: math, hidesWeekends: settings.hideWeekends && viewMode != .day && !month)
        if month {
            showMonth(from: math.startOfWeek(leftAligned ? anchor : math.startOfMonth(anchor)))
        } else {
            // a hidden Saturday gives way to the Monday
            visibleStart = strip.day(at: strip.index(of: math.visibleStart(mode: viewMode, anchor: anchor, leftAligned: leftAligned)))
            visibleDays = strip.days(from: strip.index(of: visibleStart), count: viewMode == .week ? strip.week : viewMode.dayCount)
            if dayCount != visibleDays.count { dayCount = visibleDays.count }
        }
        index.show(stripRange(from: stripColumn(of: visibleDays[0])))
        edits.follow(index)
        layout = month ? .empty : gridLayout(periodLayout(visibleDays, keepingLanes: false))
        flatTimed = layout.timed.flatMap { $0 }
        if let p = edits.pendingEdit { patchLayout(p.event) }
        showInMiniMonth()
        syncStrip(jump: strip.hidesWeekends != oldStrip.hidesWeekends || strip.math.calendar != oldStrip.math.calendar || viewMode != stripMode)
        stripMode = viewMode
    }

    /// Puts an edited event into the drawn layout without rebuilding it (text edits: title, place, notes).
    func patchLayout(_ e: CalendarEvent) {
        for d in layout.timed.indices {
            for i in layout.timed[d].indices where layout.timed[d][i].event.id == e.id { layout.timed[d][i].event = e }
        }
        if layout.allDayEvents[e.id] != nil { layout.allDayEvents[e.id] = e }
        if stripAllDay.events[e.id] != nil { stripAllDay.events[e.id] = e }
        flatTimed = layout.timed.flatMap { $0 }
        dayGeneration += 1
        layoutGeneration += 1
    }

    func refreshUpcoming() {
        let today = math.startOfDay(now)
        let days = DateInterval(start: math.addDays(today, -1), end: math.addDays(today, 8))
        index.pin(today: days)
        let evs = index.events(in: days)
            .filter { !hiddenCalendars.contains($0.calendarID) }
        upcoming = Upcoming.summarize(events: evs, now: now, fmt: fmt)
        refreshPanelToday(evs)
        callEvents = evs.filter { MeetingAlerts.call($0) != nil }
        refreshMeetingAlerts()
    }

    // MARK: Meeting notifications

    /// Works out which notifications show and sets the timer for the next change. The 20 s clock also calls it (via
    /// `refreshUpcoming`), so the countdowns stay current.
    func refreshMeetingAlerts() {
        alertTimer?.invalidate(); alertTimer = nil
        guard settings.meetingNotifications else { if !meetingAlerts.isEmpty { meetingAlerts = [] }; return }
        let n = alertClock
        let lead = settings.notifyOneMinuteBefore
        let list = MeetingAlerts.active(events: callEvents, now: n, closed: closedAlerts, leadMinute: lead)
        if list != meetingAlerts { meetingAlerts = list }
        // By the meeting's time, not by the visible events: hiding a calendar must not undo a close or a Join.
        closedAlerts = closedAlerts.filter { k, _ in !MeetingAlerts.isOver(key: k, now: n) }
        guard !options.freezeClock && !options.isHeadless, let next = MeetingAlerts.nextChange(events: callEvents, now: n, leadMinute: lead) else { return }
        // A delay, not a date: with `--now` the clock the alerts go by is not the wall clock.
        let t = Timer(timeInterval: next.timeIntervalSince(n) + 0.2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshMeetingAlerts() }
        }
        RunLoop.main.add(t, forMode: .common)
        alertTimer = t
    }

    /// The time the notifications go by: the clock to the second in the app; `now` in headless runs, which set it (`setNow`).
    private var alertClock: Date { options.freezeClock || options.isHeadless ? now : clock.time }

    /// ✕ on a notification: it comes back at the event's next reminder.
    func closeMeetingAlert(_ a: MeetingAlert) {
        closedAlerts[a.id] = alertClock
        refreshMeetingAlerts()
    }

    /// Join on a notification (or the Join key): opens the call (`joinCall`, which also ends its notifications).
    func joinMeetingAlert(_ a: MeetingAlert) { joinCall(a.event) }

    /// The call of `e` was joined (from a notification, the right column or the menu bar): it does not notify again.
    func meetingJoined(_ e: CalendarEvent) {
        closedAlerts[MeetingAlerts.key(of: e)] = .distantFuture
        refreshMeetingAlerts()
    }

    /// A click on an earlier notification (no Join yet): opens the event in Horion.
    func openMeetingAlert(_ a: MeetingAlert) {
        closedAlerts[a.id] = alertClock
        MainWindow.show()
        open(event: a.event)
        refreshMeetingAlerts()
    }

    private func settingsChanged(old: AppSettings) {
        if old.menuShortcut != settings.menuShortcut || old.appShortcut != settings.appShortcut || old.joinShortcut != settings.joinShortcut {
            MenuBarHotKey.update(settings)
        }
        if old.meetingNotifications != settings.meetingNotifications || old.notifyOneMinuteBefore != settings.notifyOneMinuteBefore {
            refreshMeetingAlerts()
        }
        if persist { settings.save() }
        if old.firstWeekday != settings.firstWeekday { localeChanged() }
        if old.showDeclined != settings.showDeclined || old.hideWeekends != settings.hideWeekends {
            reload()
        }
    }

    // MARK: Lookup

    func event(id: String?) -> CalendarEvent? {
        guard let id, var e = eventWithoutHeldRule(id) else { return nil }
        if let h = edits.heldRule, h.id == id { e.recurrence = h.rule }
        return e
    }
    func eventWithoutHeldRule(_ id: String) -> CalendarEvent? {
        edits.edited(id) ?? index.event(id: id) ?? opened.flatMap { $0.id == id ? $0 : nil }
    }
    var selectedEvent: CalendarEvent? { event(id: selectedEventID) }

    // MARK: Navigation

    /// Shows the day that contains `d` (the menu bar's "Show the day in Horion").
    func goTo(day d: Date) { showWeekend(of: d); go(to: d) }
    func goToToday() { go(to: now); scrollToHourTick += 1 }
    /// Navigation settles the draft, except when the draft itself moves to another day (`settling: false`).
    func go(to date: Date, settling: Bool = true) {
        if settling { settleDraft() }
        let day = math.startOfDay(date)
        anchor = day
        leftAligned = false
        gridScroll.steer()
        reload(moved: true)
    }
    func step(_ direction: Int) {
        settleDraft()
        if viewMode == .month { anchor = math.addMonths(visibleStart, direction); leftAligned = false }
        else { lead(from: strip.day(at: strip.index(of: visibleStart) + direction * dayCount)) }
        gridScroll.steer()
        reload(moved: true)
    }
    func next() { step(1) }
    func previous() { step(-1) }
    /// The new view shows `day`, else the day of the open event or of the cursor.
    func setMode(_ m: ViewMode, day: Date? = nil) {
        if let day { go(to: day) }
        guard m != viewMode else { return }
        settleDraft()
        endDrag()
        // The new view shows something that was on screen: today, else the first day of the month in the title.
        if viewMode == .month { anchor = isCurrentPeriodToday ? math.startOfDay(now) : max(visibleStart, visibleDays[0]); leftAligned = false }
        else if m == .month { anchor = periodMonth }
        if let d = day ?? selectedEvent?.start ?? visibleCursor?.day { anchor = math.startOfDay(d); leftAligned = false }
        viewMode = m
        if m != .week { leftAligned = false }
        reload()
        if m != .month, let e = selectedEvent { showWeekend(of: e.start) }
    }
    /// Mini calendar month chevrons: moves the anchor by whole months.
    func stepMiniMonth(_ d: Int) { miniMonth = math.addMonths(miniMonth, d) }
    /// Calendars appear late (Google accounts attach after launch), so the hidden set follows every store change.
    private func updateHiddenCalendars() {
        let hidden = calendarsToHide
        if hidden != hiddenCalendars { hiddenCalendars = hidden }
        (store as? CompositeStore)?.hiddenCalendarIDs = hidden
        // the open event would be open with nothing on the grid
        if let e = selectedEvent, !isDraftOpen, hidden.contains(e.calendarID) { deselect() }
    }
    /// Identity of what the grid shows: a change slides the content in.
    var periodID: String { "\(viewMode.title)|\(visibleStart.timeIntervalSince1970)" }

    var isCurrentPeriodToday: Bool { visibleDays.contains { math.isSameDay($0, now) } }

    // MARK: Selection

    func select(eventID: String?, focusTitle: Bool = false) {
        if eventID != selectedEventID { commitFields(); flushPendingEdit() }
        selectedEventID = eventID
        if focusTitle && eventID != nil { requestTitleFocus() }
    }

    func deselect() {
        commitFields(); flushPendingEdit()
        settleDraft()
        column = .agenda
        gridCursor = nil
    }

    // MARK: Search

    private func runSearch() {
        let q = searchText.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { searchGroups = []; index.endSearch(); return }
        // the days around the view answer at once; the rest of the two years arrives in the background and runs this again
        searchGroups = EventSearch.search(index.searchable(around: now).filter { !hiddenCalendars.contains($0.calendarID) }, query: q, math: math, near: now)
    }

    func openSearchResult(_ e: CalendarEvent) {
        if viewMode == .month { viewMode = .week; reload() }
        showWeekend(of: e.start)
        go(to: e.start)
        opened = e
        select(eventID: e.id)
        scrollToHourTick += 1
    }

    // MARK: Toast

    func showToast(_ text: String, undo: Bool = false) {
        let t = ToastState(text: text, undo: undo)
        toast = t
        if options.freezeClock { return }
        after(6) { [weak self] in
            if self?.toast?.id == t.id { self?.toast = nil }
        }
    }
    func dismissToast() { toast = nil }

    /// ISO week number of the first visible day's week row ("Week 40", as the mockup's header).
    var weekLabel: String { "Week \(math.weekNumber(visibleStart))" }

    // MARK: Commands

    func closeOverlay() { overlay = nil }

    /// Bumped to make every focus-owning field resign (Esc while typing).
    var blurTick = 0
}
