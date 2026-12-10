import Testing
import Foundation
@testable import Horion

/// HORION-33: the failure log never holds user text, and a write is logged and its error passed on.
@Suite("Failure log")
struct LogTests {
    @Test func errorsKeepOnlyKindAndCode() {
        // Google's answer to a refused write can quote the event: only the status stays
        let e = GoogleCalendarAPI.APIError.status(400, #"{"summary": "Lunch with ana@example.com"}"#)
        #expect(Log.Value.error(e).description == "error=http-400")
        #expect(Log.Value.error(GoogleCalendarAPI.APIError.decoding("key 'summary' Lunch")).description == "error=decoding")
        #expect(Log.Value.error(URLError(.notConnectedToInternet)).description == "error=URLError/-1009")
        let ns = NSError(domain: "EKErrorDomain", code: 3, userInfo: [NSLocalizedDescriptionKey: "Lunch with Ana"])
        #expect(Log.Value.error(ns).description == "error=EKErrorDomain/3")
    }

    @Test func idsAreHashed() {
        let raw = "google:ana@example.com/primary/abc123"
        let v = Log.Value.id(raw).description
        #expect(!v.contains("ana"))
        #expect(v.range(of: #"^id=[0-9a-f]{8}$"#, options: .regularExpression) != nil)
        #expect(v == Log.Value.id(raw).description, "the same id gives the same hash, so lines can be matched")
        #expect(Log.Value.id("").description == "id=-")
    }

    @Test func checkLogsAndRethrows() {
        struct Boom: Error {}
        #expect(Log.check(.store, "test write", .n("events", 1)) { 7 } == 7)
        #expect(throws: Boom.self) { try Log.check(.store, "test write") { throw Boom() } }
    }
}
