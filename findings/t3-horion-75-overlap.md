# Findings: overlapping events (HORION-75)

- 2026-12-23 | work | medium | week | a small task lay on the title of the event behind it, and narrow blocks cut their title without "…" | fixed: yes, the title goes around the task
- 2026-12-23 | work | low | week | the "not sent" dot lay on the end of a narrow title | fixed: yes
- 2026-12-23 | work | low | week | with four or more events close together the layout can run out of room, and a short task that ends just as another event starts can still touch its title (about 1 of 1000 random days with up to four events, 2 of 300 with up to five) | fixed: no, it needs a new layout rule
- 2026-12-23 | review | medium | week | the text of a new event was drawn over the title of the event under it | fixed: yes
- 2026-12-23 | review | low | week | the title of a 20 minute event was cut for a block that starts after it ends | fixed: yes, with a test
- 2026-12-23 | review | low | week | a block on top of a longer one lost its time and title lines as if it was covered | fixed: yes, with a test
- 2026-12-23 | review | low | week | zoomed far out (under about 38 pt an hour) a block 25 minutes in still covers a part of the title: the layout counts in minutes, not in points | fixed: no, only at the smallest zoom; the title now moves up as far as it can
- 2026-12-23 | missed by check | medium | week | the layout tests compared block positions with the mockup, and the mockup had the same covered titles | fixed: yes, a test looks at titles under blocks in 1000 random days
