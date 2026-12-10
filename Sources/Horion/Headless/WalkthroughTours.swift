import SwiftUI
import HorionKit

/// Every tour, in the order scripts/verify.sh runs them. A new tour is added here and in no other place:
/// `--walkthrough <name>` runs one, `--walkthrough --list` prints the names and scripts/verify.sh runs each of them.
@MainActor
struct Tour {
    let name: String
    let run: @MainActor (Driver, AppModel) -> Void
    /// What the window shows instead of `RootView` (a tour that adds something on top of the app).
    var root: (@MainActor (AppModel) -> AnyView)? = nil
    /// Only for a tour that fails because of a known bug in the app that has its own ticket: "HORION-<n>: <what fails>".
    /// scripts/verify.sh still runs the tour, prints a loud KNOWN RED line and goes on. Remove it with the fix.
    var knownRed: String? = nil

    static let all: [Tour] = [
        Tour(name: "e2e", run: Walkthrough.tour),
        Tour(name: "v4-a", run: WalkthroughV4.a),
        Tour(name: "v4-b", run: WalkthroughV4.b),
        Tour(name: "v4-c-1", run: WalkthroughV4.c1),
        Tour(name: "v4-c-2", run: WalkthroughV4.c2),
        Tour(name: "v4-c-3", run: WalkthroughV4.c3),
        Tour(name: "v4-c-4", run: WalkthroughV4.c4),
        Tour(name: "v4-d-1", run: WalkthroughV4.d1),
        Tour(name: "v4-d-2", run: WalkthroughV4.d2),
        Tour(name: "v4-d-3", run: WalkthroughV4.d3),
        Tour(name: "v4-d-4", run: WalkthroughV4.d4),
        Tour(name: "v4-d-5", run: WalkthroughV4.d5),
        Tour(name: "v4-d-6", run: WalkthroughV4.d6),
        Tour(name: "v4-e-1", run: WalkthroughV4.e1),
        Tour(name: "v4-e-2", run: WalkthroughV4.e2),
        Tour(name: "v4-e-3", run: WalkthroughV4.e3),
        Tour(name: "v4-e-4", run: WalkthroughV4.e4),
        Tour(name: "v4-e-hidden", run: WalkthroughV4.hiddenCalendars),
        Tour(name: "v4-e-email", run: WalkthroughEmailReminders.run, root: WalkthroughMeetingAlerts.root),
        Tour(name: "tab", run: Walkthrough.tabTour),
        Tour(name: "all-day-drag", run: WalkthroughAllDay.run),
        Tour(name: "meeting-alerts", run: WalkthroughMeetingAlerts.run, root: WalkthroughMeetingAlerts.root),
        Tour(name: "repeat", run: WalkthroughRepeat.run),
        Tour(name: "repeat-rules", run: WalkthroughRepeatRules.run),
        Tour(name: "undo-repeat", run: WalkthroughUndoRepeat.run),
        Tour(name: "keep-typed", run: WalkthroughKeepTyped.run),
        Tour(name: "clock-change", run: WalkthroughClockChange.run),
    ]

    static func named(_ name: String?) -> Tour? { all.first { $0.name == (name ?? "e2e") } }

    /// `--walkthrough --list`: one tour per line; a known red tour adds a tab and "known red: <reason>".
    static func printList() {
        for t in all { print(t.name + (t.knownRed.map { "\tknown red: \($0)" } ?? "")) }
    }
}
