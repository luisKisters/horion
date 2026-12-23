import Foundation
import HorionKit

struct LaunchOptions {
    /// The demo data: the mockup-v4 week (default) or the mockup-v11 `?demo=1` week (`--fixture v11`).
    enum Fixture: String { case v4, v11 }
    var fixture: Fixture = .v4
    /// `--demo` (or its old alias `--fixture v4`): the design/mockup-v4 week (`DemoDataV4`) with its clock (Sun 4 Oct 2026 15:10) and 46 pt hours.
    var demo = false
    var now: Date?
    var freezeClock = false
    /// Real app: print process-start-to-first-window-content time and quit (used by scripts/verify.sh).
    var printLaunch = false
    /// `--new-invitation` (demo only): the next open invitation of the demo data counts as just arrived.
    var newInvitation = false
    /// `--no-open-links` (scripts/ui-check.sh): Join shows the toast instead of opening the call in the browser.
    var noOpenLinks = false

    /// `--onboarding`: demo data as a new user sees it. The sign-in is answered by the demo Google server.
    var onboarding = false

    /// The harness: nothing may leave the process (no browser, no pasteboard, no Contacts), and no live clock.
    var isHeadless = false

    static func parse(_ args: [String]) -> LaunchOptions {
        var o = LaunchOptions()
        var i = 1
        func value() -> String? { i += 1; return i < args.count ? args[i] : nil }
        while i < args.count {
            switch args[i] {
            case "--demo": o.demo = true
            case "--now": o.now = value().flatMap(parseNow)
            case "--fixture": o.demo = true; if let f = value().flatMap(Fixture.init) { o.fixture = f }       // `--fixture v4` / `v11`
            case "--onboarding": o.demo = true; o.onboarding = true
            case "--freeze-clock": o.freezeClock = true
            case "--print-launch": o.printLaunch = true
            case "--no-open-links": o.noOpenLinks = true
            case "--new-invitation": o.newInvitation = true
            default: break
            }
            i += 1
        }
        if o.demo && o.now == nil { o.now = o.fixture == .v11 ? DemoDataV11.now : DemoDataV4.now }
        return o
    }

    /// "2026-09-29T11:48" interpreted in Europe/Berlin (the demo zone); also accepts full ISO 8601 with offset.
    static func parseNow(_ s: String) -> Date? {
        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: s) { return d }
        let parts = s.split(whereSeparator: { "-T: ".contains($0) }).compactMap { Int($0) }
        guard parts.count >= 3 else { return nil }
        return DemoDataV4.math.date(year: parts[0], month: parts[1], day: parts[2], hour: parts.count > 3 ? parts[3] : 0, minute: parts.count > 4 ? parts[4] : 0)
    }

    /// When this process started (`--print-launch`, the speed check).
    static var processStart: Date {
        var kp = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        sysctl(&mib, 4, &kp, &size, nil, 0)
        let tv = kp.kp_proc.p_un.__p_starttime
        return Date(timeIntervalSince1970: Double(tv.tv_sec) + Double(tv.tv_usec) / 1_000_000)
    }
}
