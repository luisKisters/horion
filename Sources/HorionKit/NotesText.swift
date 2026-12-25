import Foundation

/// Notes as people read them. Google and Outlook store some notes as HTML ("<b>Agenda</b><br>…").
public enum NotesText {
    private static let tag = #"</?(?:a|b|i|u|s|em|strong|br|p|div|span|ul|ol|li|h[1-6]|hr|font|pre|table|tbody|tr|td|html-blob)(?:\s[^<>]*)?/?>"#
    private static let entities = [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&amp;", "&")]

    /// The text without its tags: lines stay lines, list items get a "•", and a link keeps its address. Text that is not HTML stays as it is.
    public static func plain(_ s: String) -> String {
        // one tag alone can be typed ("List<a>"): HTML also closes one, or breaks a line
        guard s.contains("<"), s.range(of: #"<br\s*/?>|</(?:a|b|i|u|em|strong|p|div|span|ul|ol|li|h[1-6]|font|pre|table|html-blob)>"#, options: [.regularExpression, .caseInsensitive]) != nil else { return s }
        var t = s
        func swap(_ pattern: String, _ with: String) { t = t.replacingOccurrences(of: pattern, with: with, options: [.regularExpression, .caseInsensitive]) }
        // a link that says its own address stays one address
        swap(#"<a\s[^<>]*href="([^"]*)"[^<>]*>\s*\1\s*</a>"#, "$1")
        swap(#"<a\s[^<>]*href="((?:https?|mailto):[^"]*)"[^<>]*>(.*?)</a>"#, "$2 ($1)")
        swap(#"\s*<li(?:\s[^<>]*)?>"#, "\n\u{2022} ")
        swap(#"<br\s*/?>|</(?:p|div|ul|ol|h[1-6]|tr)>"#, "\n")
        swap(tag, "")
        for (from, to) in entities { t = t.replacingOccurrences(of: from, with: to) }
        t = t.replacingOccurrences(of: "\n+\u{2022}", with: "\n\u{2022}", options: .regularExpression)
        swap(#"\n{3,}"#, "\n\n")
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The web and mail addresses in a text, with their places.
    public static func links(_ s: String) -> [(range: Range<String.Index>, url: URL)] {
        guard s.contains("://") || s.contains("www.") || s.contains("@"), let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        return d.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { m in
            guard let r = Range(m.range, in: s), let u = m.url, ["https", "http", "mailto"].contains(u.scheme?.lowercased()) else { return nil }
            return (r, u)
        }
    }
}
