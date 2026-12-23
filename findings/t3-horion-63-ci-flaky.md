# t3/horion-63-ci-flaky

- 2026-12-23 | missed by check | medium | tests | Google tests held the main actor while they waited for the demo sync. When other tests blocked every worker thread, the sync got no thread, the wait ran out, and a force unwrap crashed the whole run (CI of #86 and #90) | fixed: yes, they wait with `waitOnMainLoop`, which lets the main actor run, and fail with `#require`
- 2026-12-23 | missed by check | low | tests | Why the checks missed it: a Mac has 8 or more worker threads, GitHub's runner has 3 | fixed: no, a run with one worker thread hangs in the gated tests, so only GitHub's runner shows it
