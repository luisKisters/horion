import Testing
@testable import Horion

/// HORION-32: one list of tours (`Tour.all`); scripts/verify.sh runs every tour in it.
@MainActor
@Suite("Tour list")
struct TourListTests {
    @Test func namesAreUniqueAndTheDefaultIsTheEndToEndTour() {
        let names = Tour.all.map(\.name)
        #expect(Set(names).count == names.count)
        #expect(names.allSatisfy { !$0.isEmpty && !$0.hasPrefix("-") && !$0.contains("\t") })
        #expect(Tour.named(nil)?.name == "e2e")
        #expect(Tour.named("no-such-tour") == nil)
    }

    @Test func toursThatWereInNoCheckAreInTheList() {
        for name in ["all-day-drag", "meeting-alerts"] { #expect(Tour.named(name) != nil, "\(name)") }
    }

    @Test func listFlagParses() {
        let o = LaunchOptions.parse(["Horion", "--walkthrough", "--list"])
        #expect(o.walkthrough && o.listTours && o.tour == nil)
    }
}
