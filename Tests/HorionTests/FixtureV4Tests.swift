import Testing
import Foundation
import HorionKit
@testable import Horion

@MainActor
func makeModelV4() -> AppModel {
    let o = LaunchOptions.parse(["Horion", "--fixture", "v4", "--freeze-clock"])
    return AppModel(store: DemoStore(), options: o, persist: false)
}

/// design/current/index.html (the live mockup, which keeps the demo week of mockup-v4), read from the source tree.
func mockupV4HTML() throws -> String {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("design/current/index.html")
    return try String(contentsOf: url, encoding: .utf8)
}

@MainActor
@Suite("v4 fixture matches the demo week of design/current")
struct FixtureV4Tests {

    @Test func weekHasTheMockupCountsOfTimedAndAllDayEvents() throws {
        let store = DemoStore()
        let week = DateInterval(start: DemoDataV4.weekStart, end: DemoDataV4.math.addDays(DemoDataV4.weekStart, 7))
        let events = store.events(in: week)
        #expect(events.filter { !$0.isAllDay }.count == 53)
        #expect(events.filter(\.isAllDay).count == 14)
        // The same counts as the mockup's RAW and RAW_AD tables.
        let html = try mockupV4HTML()
        let rawRows = html.matches(of: #/\['\w+', \d, '\d\d:\d\d', '\d\d:\d\d', /#).count
        let block = html.range(of: "const RAW_AD = [").map { html[$0.upperBound...] }.flatMap { s in s.range(of: "];").map { s[..<$0.lowerBound] } } ?? ""
        let adRows = block.matches(of: #/\[\d, \d, '/#).count
        #expect(rawRows == 53 && adRows == 14)
    }

    @Test func wednesdayHasFlatCleaningAndClubBoardMeeting() {
        let m = makeModelV4()
        let wed = m.layout.timed[2].map(\.event.title)
        #expect(wed.contains("Flat cleaning") && wed.contains("Club board meeting"))
        let cleaning = m.layout.timed[2].first { $0.event.title == "Flat cleaning" }!.event
        #expect(cleaning.status == .declined && m.fmt.timeRange(cleaning.start, cleaning.end).hasPrefix("18:00"))
        // Club board meeting is not answered yet.
        let board = m.layout.timed[2].first { $0.event.title == "Club board meeting" }!.event
        #expect(board.status == .needsAction && board.myReply == .needsAction && board.isUnaccepted && board.isRecurring && board.conferencing.contains("oet-mzpa-wdr"))
    }

    @Test func everyAddressUsesAReservedExampleDomain() {
        let reserved = ["example.com", "example.org", "example.net"]
        func ok(_ email: String) -> Bool {
            let domain = email.split(separator: "@").last.map(String.init) ?? ""
            return reserved.contains(domain) || domain.hasSuffix(".example") || domain == "example"
        }
        let all = DemoDataV4.people.map(\.email) + DemoDataV4.accounts.map(\.name) + DemoDataV4.teammates.map(\.email)
        #expect(all.count > 10)
        for a in all { #expect(ok(a), "\(a) is not a reserved example domain") }
    }
}
