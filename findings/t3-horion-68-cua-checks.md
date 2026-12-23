# HORION-68: tours out, harness split

- 2026-12-23 | review | low | scripts | app.sh ended without a message when the harness build failed with no "error:" line | fixed: yes
- 2026-12-23 | review | low | event panel | PopItem kept an unused key parameter | fixed: yes
- 2026-12-23 | review | low | design | states.json named the old way to take a snapshot; the app now ignores that flag and would open real calendars | fixed: yes
- 2026-12-23 | review | low | harness | OffscreenWindow had an unused resize, a click helper and a hidden switch for the tours | fixed: yes
- 2026-12-23 | review | low | app model | a comment named the deleted drivers | fixed: yes
- 2026-12-23 | review | low | docs | artifacts/dmg-audit/README.md names the deleted audit-evidence.py | fixed: no, the old pictures and that folder are cleaned up in the second PR of HORION-68

Second PR: the checks with real clicks.

- 2026-12-23 | missed by check | medium | search | after search, Return, Esc the old search came back (the tours never pressed Esc at the end; the new check `search` found it) | fixed: yes, by HORION-70 (#101)
- 2026-12-23 | missed by check | medium | event panel | text typed within about 0.6 s of C or a drag does not reach the title: the letters act as shortcuts and the new event is lost (the tours waited; the checks `keyboard` and `event-by-drag` found it) | fixed: no, HORION-74 fixes it
- 2026-12-23 | review | low | accessibility | grid events, all-day events, icon buttons and switches had no element or no name, so VoiceOver could not reach them | fixed: yes
- 2026-12-23 | health check | medium | scripts | the speed check counted the build before it as launch time (`exec` keeps the start time of the process) | fixed: yes
- 2026-12-23 | health check | low | scripts | Cua Spaces 0.31.26 on the MacBook Pro loses a key now and then (1 of 19) | fixed: no, a failed check runs once more there; the Air (cua-driver) lost 0 of 24
- 2026-12-23 | review | high | scripts | the check join-key looked for the old width of the notification; ui-check went on after somebody took the mouse | fixed: yes
- 2026-12-23 | review | medium | scripts | the installed Horion was quit before the idle check; the key check could pass without a save; the click scale came from one unchecked move | fixed: yes
- 2026-12-23 | review | medium | accessibility | an event over midnight gave two elements the same id | fixed: yes
- 2026-12-23 | review | low | accessibility | events in the month view have no names | fixed: no, HORION-72 rebuilds the month view
- 2026-12-23 | missed by check | high | time grid | a drag on empty grid often makes no event: on the MacBook Air 0 of 8 drags made one on `next` after #95 and #101, on the MacBook Pro 5 of 8; before them the same check made the event on both (the search field took the keyboard and the empty event was dropped; no test does a real drag, the check `event-by-drag` found it) | fixed: no, HORION-74 has the fix
