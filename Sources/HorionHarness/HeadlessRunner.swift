import AppKit
import SwiftUI
import HorionKit
@testable import Horion

struct HarnessOptions {
    /// What the model gets: the demo week, its clock stopped.
    var app: LaunchOptions
    var snapshot: String?
    var out: String?
    var perf = false
    var size = CGSize(width: 1440, height: 900)
    var scale: CGFloat = 2

    static func parse(_ args: [String]) -> HarnessOptions {
        func value(_ flag: String) -> String? {
            args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
        }
        let snapshot = value("--snapshot")
        let fixture = snapshot?.hasPrefix("v11-") == true ? ["--fixture", "v11"] : []
        var o = HarnessOptions(app: LaunchOptions.parse(args + ["--demo", "--freeze-clock"] + fixture), snapshot: snapshot, out: value("--out"))
        o.app.isHeadless = true
        o.app.onboarding = snapshot?.hasPrefix("onboarding") == true
        o.perf = args.contains("--perf")
        if let s = value("--scale").flatMap(Double.init) { o.scale = CGFloat(s) }
        if let v = value("--size")?.split(separator: "x").compactMap({ Double($0) }), v.count == 2 { o.size = CGSize(width: v[0], height: v[1]) }
        return o
    }
}

@MainActor
enum HeadlessRunner {
    static var keep: [AnyObject] = []

    static func start(_ o: HarnessOptions) {
        setvbuf(stdout, nil, _IOLBF, 0)
        // Grey-scale text in the offscreen frames, for this process only: the argument domain is volatile, so nothing is written to the
        // app's defaults (a persisted value would leak into the real app).
        var args = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        args["AppleFontSmoothing"] = 0
        UserDefaults.standard.setVolatileDomain(args, forName: UserDefaults.argumentDomain)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.applicationIconImage = NSImage(contentsOfFile: "design/icon/AppIcon.icns")
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                let code: Int32
                if let s = o.snapshot { code = runSnapshot(s, o) }
                else if o.perf { code = Perf.run(o) }
                else { print("usage: --snapshot <state> --out <png> [--size WxH] [--scale n] | --perf"); code = 2 }
                fflush(stdout)
                exit(code)
            }
        }
        app.run()
    }

    static func makeModel(_ o: HarnessOptions, dense: Bool = false) -> AppModel {
        let demo = DemoStore(dense: dense, around: o.snapshot != nil, fixture: o.app.fixture)
        // the accounts snapshot: the demo store behind a CompositeStore, so a demo Google account can join it
        let google = o.snapshot.map { SnapshotServices.googleStates.contains($0.components(separatedBy: "~")[0]) } == true
        return AppModel(store: google ? CompositeStore(base: o.app.onboarding ? DemoStore(authorization: .notDetermined) : demo) : demo, options: o.app, persist: false)
    }

    static func runSnapshot(_ requested: String, _ o: HarnessOptions) -> Int32 {
        Motion.forcedInstant = true
        // any window state in Paper: "<state>~paper" (v4-calendar~paper, v4-settings~paper)
        // "~12h": the 12-hour clock. "~contrast": "Increase contrast" of macOS. They can be joined: "v11-week~paper~12h".
        let parts = requested.components(separatedBy: "~"), state = parts[0], forcePaper = parts.contains("paper")
        InkRGB.strongContrast = parts.contains("contrast")
        let model = state == "empty-access" ? AppModel(store: DemoStore(authorization: .notDetermined), options: o.app, persist: false) : makeModel(o)
        if parts.contains("12h") { model.use24h = false }
        guard let out = o.out else { print("--snapshot needs --out"); return 2 }
        KeyRouter.shared.install(model: model)
        if let code = SnapshotMenuBar.run(state, model, o, out: out) { return code }
        if let code = SnapshotMeetingAlerts.run(state, model, o, out: out, paper: forcePaper) { return code }
        let w = OffscreenWindow(RootView().environment(model), size: o.size, dark: true)
        keep.append(w)
        w.settle(6)
        model.gridGeometry = model.gridGeometry
        guard SnapshotStates.apply(state, to: model) else { print("unknown state \(state)"); return 2 }
        if forcePaper { model.settings.appearance = .light }
        if forcePaper || SnapshotGrid.paper.contains(state) { w.setDark(false) }
        w.settle(8)
        let ok = w.writePNG(to: out, scale: o.scale)
        print(ok ? "wrote \(out)" : "failed \(out)")
        return ok ? 0 : 1
    }
}
