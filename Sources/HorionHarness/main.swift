import AppKit
@testable import Horion

// Off-screen pictures (`--snapshot <state> --out <png>`) and the speed check (`--perf`). Developer tool, not in Horion.app.
// Start it with scripts/app.sh.
Typeface.register()
let harness = HarnessOptions.parse(CommandLine.arguments)
MainActor.assumeIsolated { HeadlessRunner.start(harness) }
