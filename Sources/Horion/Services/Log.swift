import CryptoKit
import Foundation
import os

/// Horion's failure log: Apple's unified log, subsystem `com.luiskisters.horion`. Read it with `scripts/logs.sh`.
///
/// PRIVACY: a line never holds an event title, a description, a place, a guest, an address, a calendar name, a token or a URL.
/// The API makes that the easy path: the text is a `StaticString` (a literal, so no interpolation), and the values are only
/// `Log.Value`s, which this file alone makes: hashed ids, counts, durations, flags, spans and errors as domain and code.
/// `scripts/verify.sh` also fails on a log call that interpolates or names a user-text field, and on a `Value` made from other text.
enum Log {
    static let subsystem = "com.luiskisters.horion"

    enum Area: String, CaseIterable { case store, sync, google, auth, migration, settings, ui }

    /// One safe value of a log line. Only the factories below make one.
    struct Value: CustomStringConvertible, Sendable {
        let description: String
        fileprivate init(_ s: String) { description = s }

        /// An id, hashed to 8 hex characters with a salt kept on this Mac (Google ids contain the account's address, and the salt
        /// stops a guess of an address from being checked against a log): the same id gives the same hash on this Mac.
        static func id(_ raw: String) -> Value { Value("id=" + (raw.isEmpty ? "-" : Log.hash(raw))) }
        static func n(_ name: StaticString, _ count: Int) -> Value { Value("\(name)=\(count)") }
        static func flag(_ name: StaticString, _ on: Bool) -> Value { Value("\(name)=\(on)") }
        static func ms(since start: ContinuousClock.Instant) -> Value {
            let d = ContinuousClock.now - start
            return Value("ms=\(d.components.seconds * 1000 + d.components.attoseconds / 1_000_000_000_000_000)")
        }
        static func span(_ s: EditSpan) -> Value { Value("span=\(s)") }
        /// An error as its kind and code only: no message, no server answer (that can hold an event's text).
        static func error(_ e: Error) -> Value { Value("error=" + Log.describe(e)) }
    }

    static func notice(_ area: Area, _ what: StaticString, _ values: Value...) { write(.default, area, what, values) }
    static func error(_ area: Area, _ what: StaticString, _ values: Value...) { write(.error, area, what, values) }

    /// Runs a write: "<what> ok" on success, "<what> failed" with the error on failure (rethrown).
    @discardableResult
    static func check<T>(_ area: Area, _ what: StaticString, _ values: Value..., body: () throws -> T) rethrows -> T {
        do {
            let r = try body()
            write(.default, area, what, values + [Value("ok")])
            return r
        } catch {
            write(.error, area, what, values + [Value("failed"), .error(error)])
            throw error
        }
    }

    /// The text of one line (tests read it).
    static func line(_ what: StaticString, _ values: [Value]) -> String {
        ([what.description] + values.map(\.description)).joined(separator: " ")
    }

    private static let loggers = Dictionary(uniqueKeysWithValues: Area.allCases.map { ($0, Logger(subsystem: subsystem, category: $0.rawValue)) })

    private static func write(_ level: OSLogType, _ area: Area, _ what: StaticString, _ values: [Value]) {
        let text = line(what, values)
        // public: every part is safe by construction (see above); private would show only "<private>"
        loggers[area]?.log(level: level, "\(text, privacy: .public)")
    }

    static func hash(_ raw: String) -> String {
        SHA256.hash(data: salt + Data(raw.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
    }

    /// 16 random bytes, made once per user.
    private static let salt: Data = {
        let key = "horion.logSalt"
        if let d = UserDefaults.standard.data(forKey: key), d.count == 16 { return d }
        let d = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
        UserDefaults.standard.set(d, forKey: key)
        return d
    }()

    /// Known errors by name (with the HTTP status); any other error as its domain and code.
    static func describe(_ e: Error) -> String {
        switch e {
        case GoogleCalendarAPI.APIError.status(let code, _): return "http-\(code)"
        case GoogleCalendarAPI.APIError.decoding: return "decoding"
        case GoogleCalendarAPI.APIError.gone: return "gone"
        case GoogleCalendarAPI.APIError.unauthorized: return "unauthorized"
        case GoogleCalendarAPI.APIError.needsReconnect: return "needs-reconnect"
        case let u as URLError: return "URLError/\(u.errorCode)"
        default:
            let ns = e as NSError
            return "\(ns.domain)/\(ns.code)"
        }
    }
}
