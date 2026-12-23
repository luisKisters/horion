# HORION-68: more checks with real clicks

- 2026-12-23 | missed by check | medium | accessibility | the switches in Settings, on the first-launch card and in the event panel had no element, so VoiceOver could not find them; #109 said they had names, but no check looked for one | fixed: yes, and the check `settings` clicks one
- 2026-12-23 | missed by check | low | time grid | ⌥ was read from the keyboard and not from the mouse event, so a drag with ⌥ sent by another program (Cua) moved the event; the unit test passes ⌥ in by hand | fixed: yes, the check `copy-by-drag` does it for real
- 2026-12-23 | health check | medium | scripts | on the MacBook Air a double-click could not be sent at all: cua-driver's `double_click` knows no `scope` (found by HORION-72) | fixed: yes
- 2026-12-23 | review | high | scripts | `month-scroll` and `week-scroll` looked for things that were already on screen: they passed also when the day number or the wheel did nothing | fixed: yes
- 2026-12-23 | review | medium | month view | a month drag showed a move while ⌥ on the mouse event made a copy | fixed: yes
- 2026-12-23 | review | low | accessibility | the month's elements were counted, not named by their event, so VoiceOver could jump to another one after a change | fixed: yes
- 2026-12-23 | review | low | scripts | `onboarding` did not look at the calendar behind the card; `settings` could click the wrong "Calendars" | fixed: yes
- 2026-12-23 | review | low | scripts | `month-scroll` needs a day with "+n more": a window that is much taller shows every event | fixed: no, the demo day has ten events and no Mac here is that tall
- 2026-12-23 | health check | low | scripts | a macOS permission question stands over the grid on the MacBook Air; clicks under it are refused, so the checks use other days | fixed: no, only Luis may answer it
- 2026-12-23 | health check | medium | scripts | the nightly check on GitHub was red on speed (week p95 34 to 49 ms on the shared machine), so it never got to the launch and the DMG | fixed: yes, GitHub prints the speed and does not judge it; the MacBook Air does
- 2026-12-23 | missed by check | medium | time grid, month | `next` got slower tonight (month p95 16 to 27 ms on the MacBook Air): #97, #100 and a later merge; only the full verify.sh measures speed, and the pull requests ran --fast | fixed: no, HORION-72 works on it
