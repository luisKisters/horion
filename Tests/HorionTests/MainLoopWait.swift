import Testing
import Foundation
@testable import Horion

/// Waits until `done` without holding the main actor (HORION-63). A store with the default `deliver` hands its answers to the main
/// run loop, so each turn runs the run loop once; then it sleeps, so the main-actor work of other tests runs in between.
/// A loop that holds the main actor can starve itself: a gated test keeps a worker thread at its gate until its main-actor code
/// opens it, and when every worker thread waits at a gate, the answer this test waits for gets no thread.
@MainActor
func waitOnMainLoop(_ what: Comment, upTo seconds: TimeInterval = 20, sourceLocation: SourceLocation = #_sourceLocation,
                    until done: () -> Bool) async throws {
    let end = Date().addingTimeInterval(seconds)
    // The tests share the main thread: on a slow Mac the time can be over after a few turns of this one. Each step of what it waits for needs a turn.
    var turns = 0
    while !done() && (Date() < end || turns < 1000) {
        turns += 1
        RunLoop.main.run(mode: .default, before: Date())
        try await Task.sleep(nanoseconds: 2_000_000)
    }
    try #require(done(), what, sourceLocation: sourceLocation)
}

extension AppModel {
    /// `connectDemoGoogle()` for tests: its wait lets the other tests run (`waitOnMainLoop`), and a sync that does not finish fails
    /// the test with a message.
    func connectDemoGoogleAndWait(sourceLocation: SourceLocation = #_sourceLocation) async throws -> GoogleStore {
        try #require(store is CompositeStore, sourceLocation: sourceLocation)
        let g = services.google.connectDemo()
        try await waitOnMainLoop("the demo Google account synced", sourceLocation: sourceLocation) { services.google.isIdle }
        storeChanged()
        return g
    }
}
