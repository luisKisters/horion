# Guests and invitations, from the last review of #125: findings

- 2026-12-25 | missed by check | high | guests | "Save" on a new event mailed a guest whose address was still in the field | fixed: yes, the question comes first, with a test. Why missed: the test of typed guests left the event by a click elsewhere, never by the button
- 2026-12-25 | review | medium | time grid, month, keys | An invitation from somebody else could be dragged, made longer or moved with the arrows, though the panel locks its time | fixed: yes, it goes back and says why, with a test; a copy by dragging with Option still works
- 2026-12-25 | review | medium | invitations | "Going?" in the menu bar can answer on a colleague's shared calendar when both are invited | fixed: no, needs its own ticket
- 2026-12-25 | review | low | guests | The last guest taken off and the event then deleted at once: the guest is not told | fixed: no, needs its own ticket
- 2026-12-25 | review | low | time grid | The ends of a locked event still showed the pointer for pulling, and an Option-drag from there did not copy | fixed: yes, before the PR
- 2026-12-25 | review | low | invitations | Google lets the organizer allow guests to change an event; the panel locks its time all the same, and now the grid does too | fixed: no, needs its own ticket for both
