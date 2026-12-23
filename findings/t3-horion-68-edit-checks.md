# HORION-68: checks for changing events

- 2026-12-23 | missed by check | medium | time grid | while a new event is made, every day had it in its layout, hours below its end: VoiceOver found it seven times and each day was laid out again; nothing looked at the days beside it (the check `guests` found it) | fixed: yes, with a test
- 2026-12-23 | review | low | accessibility | the button that opens the all-day lane had a tooltip but no name | fixed: yes
- 2026-12-23 | missed by check | high | event panel | the first click on "Invite guests?" was lost while the list of people was active: its layer lay over the question (no test clicks through two layers; the check `guests` found it, 4 of 4 times) | fixed: yes
- 2026-12-23 | missed by check | low | demo data | a new event with guests had no organizer in the demo, so deleting it asked nothing; Google sets the organizer | fixed: yes, the demo does the same
- 2026-12-23 | review | medium | scripts | `repeating` did not look at runs before October 11 and could not see a run that was there twice; `guests` took a draft for a saved event | fixed: yes
- 2026-12-23 | health check | medium | scripts | `menu-bar` failed on the MacBook Air when another app stood in front: cua-driver refuses a click on the menu of a hidden app (3 of 3 times), Horion itself worked | fixed: yes
- 2026-12-23 | health check | medium | scripts | half a second of every click and key in the checks was the gliding pointer that Cua draws; 23 checks took 251 s | fixed: yes, it is off for the session of the checks
