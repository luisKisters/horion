import Testing
import Foundation
@testable import HorionKit

@Suite("Notes as people read them")
struct NotesTextTests {
    @Test func htmlBecomesText() {
        #expect(NotesText.plain("<b>Agenda</b><br>1. Budget&nbsp;&amp; plans<br/>2. Q&amp;A") == "Agenda\n1. Budget & plans\n2. Q&A")
        #expect(NotesText.plain("<p>Hi</p><ul><li>Water</li><li>Jacket</li></ul>See you") == "Hi\n\u{2022} Water\n\u{2022} Jacket\nSee you")
        #expect(NotesText.plain(#"<a href="https://x.example/a" target="_blank">https://x.example/a</a> and <a href="https://x.example/b">the doc</a>"#)
            == "https://x.example/a and the doc (https://x.example/b)")
    }

    @Test func otherTextStaysAsItIs() {
        for s in ["a < b and c > d", "Q&amp;A", "  two\n\n\n\nlines ", "Mara <mara@example.com>", "<3 you", "List<a>", "use <b> here\n", "if a<b, c>d"] { #expect(NotesText.plain(s) == s) }
    }

    @Test func linksAreFound() {
        let s = "Doc: https://x.example/a, mail mara@example.com, tomorrow at 5"
        #expect(NotesText.links(s).map(\.url.absoluteString) == ["https://x.example/a", "mailto:mara@example.com"])
        #expect(NotesText.links("no link here").isEmpty)
    }

    @Test func aChangeOfOneOccurrenceIsCarriedToAnother() {
        let t = Date(timeIntervalSince1970: 0)
        let a = CalendarEvent(id: "a", seriesID: "s", calendarID: "c", title: "Maths", start: t, end: t + 3600)
        var b = a; b.location = "Room 4"; b.start = t + 600; b.attendees = [Attendee(email: "mara@example.com")]
        var other = a; other.id = "o"; other.title = "Maths (test)"; other.start = t + 86400
        let out = EditorRows.carry(from: a, to: b, onto: other)
        #expect(out.location == "Room 4" && out.title == "Maths (test)" && out.start == other.start && out.attendees.isEmpty && out.id == "o")
    }
}
