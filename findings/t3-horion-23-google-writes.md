# t3/horion-23-google-writes

- 2026-12-10 | review | high | Google sync | A reminder or colour changed while "Send update" was on the way patched the old title back (the own fields were put onto the stale base) | yes: own fields go onto the store's copy
- 2026-12-10 | review | medium | Google sync | Own fields changed under a hold wrote the base's stale shared fields back over changes from others | yes: same fix
- 2026-12-10 | review | medium | Google sync | A held guest-list change sent the editor's full list: guests that others added were removed, removed ones came back | yes: Google's list now with my own adds and removals
- 2026-12-10 | review | high | quit | ⌘Q during a send: "Send update" in the quit dialog was cancelled while the send was on the way | yes: a send on the way counts as started
- 2026-12-10 | review | medium | Google sync | Removing the account during a send left the hold stuck as "sending" | yes: the answer reports "removed"
- 2026-12-10 | review | medium | Google sync | A plain edit or a delete of a new event whose insert had not come back lost the held send's answer | yes: the answer is kept; a delete clears the sending mark
- 2026-12-10 | review | low | Google sync | A held send on a new event whose insert then fails keeps a hold for an event that is gone; quit asks until Discard | no: rare (a send within the insert's first second); dropping the hold on failure could lose an edit in other cases
- 2026-12-10 | review | medium | Google sync | Series writes ("this and following", "all", a series reply) resynced 0.5 s after the start, so a slow answer still jumped back | yes partly: the resync now runs after the answer; between the answer and the resync the old copy shows briefly
- 2026-12-10 | review | low | Google sync | Toast "…in Settings.. Your changes are kept." had two full stops | yes
- 2026-12-10 | review | low | editor | A second Send while one is on the way does nothing and shows nothing | no: visual change, Google answers in about a second
- 2026-12-10 | review | low | Google sync | Guest replies for a held send are read from the shown copy, which can be another open write's local copy | no: low, needs the raw server list
- 2026-12-10 | review | low | Google sync | Before sending, the hold still shows the base's other fields (for example the old place) until Google answers | no: the answer replaces it; a full merge in the editor is a new ticket
- 2026-12-10 | missed by check | high | Google sync | G3: "Update sent" before Google answered | the tests used DemoStore, which writes at once, and the Google tests never went through the panel
- 2026-12-10 | missed by check | medium | Google sync | G4: a late send undid other people's changes | no test changed the server between the hold and the send
- 2026-12-10 | missed by check | low | Google sync | G14: an open write jumped back during a sync | no test let a sync finish while a write was on the way
