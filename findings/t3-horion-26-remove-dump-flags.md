# Findings: t3/horion-26-remove-dump-flags

- 2026-12-10 | health check | medium | menu bar | `--dump-menubar` printed the real menu bar events for any program that started Horion; `--open-menubar` was unused too (audit P3) | fixed: yes, both flags, `dump()` and `hintName` removed
- 2026-12-10 | missed by check | medium | menu bar | the flag got past earlier reviews | no: no check looks for debug flags that read real data in the shipped app; reviews saw it as a debug aid
- 2026-12-10 | review | low | menu bar | `let bar` in `HorionApp.swift` is now used once and could be inlined | no: keeps the diff small
- 2026-12-10 | review | low | menu bar | `MenuBarController.rebuild(_:)` could be `private` | no: outside this ticket
