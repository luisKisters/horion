import Foundation

/// A day and time read from the title of a new event: "Lunch with Maya tomorrow 13:00 1h". It is only ever an offer, and it is careful:
/// what could be part of a name ("Room 12", "Black Friday", "Notes for Monday") stays in the title. English and German.
///
/// The title is cut into pieces (a day, a time, a length, "all day"). Pieces side by side are one group. A group counts at the end of
/// the title or before "with", "at", "in"; with a day and a time it counts anywhere. `GoToDateParser` and `TimeParser` read the pieces.
public struct TitleReading: Equatable, Sendable {
    public struct When: Equatable, Sendable {
        /// nil: the event keeps its day.
        public var day: Date?
        /// Minutes since midnight; nil: the event keeps its time.
        public var start: Int?
        /// Minutes since the midnight before the event; more than 1440 is the next day.
        public var end: Int?
        /// Minutes. Without `end` and `length` the event keeps its length.
        public var length: Int?
        public var allDay = false
        public var repeats: Recurrence?
    }
    /// The title without the words that were read.
    public var title: String
    public var when: When

    /// The event at the time that was read. `length`: for a time on an all-day event, which has no length to keep.
    public func applied(to e: CalendarEvent, length: Int, math: CalendarMath) -> CalendarEvent {
        var e = e
        let day = math.startOfDay(when.day ?? e.start)
        if when.allDay || (e.isAllDay && when.start == nil) {
            let days = e.isAllDay ? max(1, math.daysBetween(e.start, e.end)) : 1
            e.isAllDay = true; e.start = day; e.end = math.addDays(day, days)
        } else {
            let kept = e.isAllDay ? Double(length) * 60 : e.end.timeIntervalSince(e.start)
            e.start = math.date(on: day, minutes: when.start ?? math.minutesSinceMidnight(e.start))
            e.end = when.end.map { math.date(on: day, minutes: $0) } ?? e.start.addingTimeInterval(when.length.map { Double($0) * 60 } ?? kept)
            // both typed times in the hour that a clock change skips
            if e.end <= e.start, let a = when.start, let b = when.end { e.end = e.start.addingTimeInterval(Double(b - a) * 60) }
            e.isAllDay = false
        }
        if let r = when.repeats { e.recurrence = r }
        e.title = title
        return e
    }

    // MARK: Reading

    /// nil when nothing was understood for sure.
    public static func read(_ raw: String, now: Date, math: CalendarMath) -> TitleReading? {
        let s = raw.precomposedStringWithCanonicalMapping as NSString
        let lengths = find(lengthPattern, s).compactMap { lengthPiece($0, s) }
        let days = find(dayPattern, s).compactMap { dayPiece($0, s, now: now, math: math) }
        let clocks = find(clockPattern, s).filter { m in !lengths.contains { NSIntersectionRange($0.range, m.range).length > 0 } }
            .compactMap { m in clockPiece(m, s, beside: days.first { touch($0.range, m.range, s) }) }
        // "13:00 - 10 May": the same number twice
        guard !clocks.contains(where: { c in days.contains { NSIntersectionRange($0.range, c.range).length > 0 } }) else { return nil }
        let allDay = find(allDayPattern, s).map { Piece(range: $0.range, kind: .allDay) }

        let groups = (days + clocks + lengths + allDay).sorted { $0.range.location < $1.range.location }.reduce(into: [[Piece]]()) { out, p in
            if let last = out.last?.last, touch(last.range, p.range, s) { out[out.count - 1].append(p) } else { out.append([p]) }
        }
        let timed = groups.contains { counts($0, s, timed: false) && $0.contains(where: \.isClock) }
        let read = groups.filter { counts($0, s, timed: timed) }.flatMap { $0 }
        guard !read.isEmpty else { return nil }

        var w = When()
        for p in read {
            switch p.kind {
            case .day(let d, let r, _): if w.day != nil || w.repeats != nil { return nil }; w.day = d; w.repeats = r
            case .clock(let start, let end): if w.start != nil { return nil }; w.start = start; w.end = end
            case .length(let n, _): if w.length != nil { return nil }; w.length = n
            case .allDay: w.allDay = true
            }
        }
        if w.end != nil && w.length != nil { return nil }
        // "Meeting 9 to 10 tomorrow"; a "1 to 1" is a meeting
        if w.start == nil && has(#"\b(?!1 to 1\b)\d{1,2}\s+(?:to|bis)\s+\d{1,2}\b"#, s as String) { return nil }
        if w.allDay && (w.start != nil || w.length != nil) { return nil }

        var title = s as String
        for p in read.reversed() { title = (title as NSString).replacingCharacters(in: p.range, with: " ") }
        title = title.replacingOccurrences(of: #"\(\s*\)|\s+[.,!]+(?=\s|$)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+(?=\?)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-\u{2013}"))
        // a day, a time or a rhythm that was not understood: half a reading would be a wrong one
        if !find(leftPattern, title as NSString).isEmpty { return nil }
        return TitleReading(title: title, when: w)
    }

    private struct Piece {
        enum Kind {
            /// `needsTime`: alone it is not sure ("Sat", "in 3 days").
            case day(Date?, Recurrence?, needsTime: Bool)
            case clock(Int, end: Int?)
            /// `lead`: "for 1h"; without it a length needs a day or a time beside it.
            case length(Int, lead: Bool)
            case allDay
        }
        var range: NSRange
        var kind: Kind
        /// "evening": the time beside it is after noon.
        var part = ""
        /// "at 10": at the start of a title this can be an address.
        var bare = false
        /// "12-16": only the day before it says it is a time.
        var number = false
        var isClock: Bool { if case .clock = kind { true } else { false } }
        var isWeekly: Bool { if case .day(_, let r?, _) = kind { r.weekdays.count == 1 } else { false } }
        var isDay: Bool { if case .day = kind { true } else { false } }
    }

    /// `timed`: a time was read somewhere in the title, so a day at its start counts too ("Tomorrow lunch 13:00").
    private static func counts(_ g: [Piece], _ s: NSString, timed: Bool) -> Bool {
        let clock = g.contains(where: \.isClock), day = g.contains(where: \.isDay)
        for p in g {
            if case .day(_, _, needsTime: true) = p.kind, !clock { return false }
            if case .length(_, lead: false) = p.kind, !clock && !day { return false }
        }
        let before = s.substring(to: g[0].range.location), after = s.substring(from: NSMaxRange(g[g.count - 1].range))
        if has(namePattern, before) || has(#"^\s*(?:(?:to|until|till|bis|or|oder|and|und)\b|[&/+])"#, after) { return false }
        if clock && day && !g.contains(where: \.number) { return true }
        if before.allSatisfy(\.isWhitespace) { return clock ? !g.contains { $0.bare || $0.number } : day && timed }
        return has(#"^[\s.,!?]*$|^,?\s+(?:with|mit|at|in|im|bei)\b|^,?\s+@"#, after)
    }

    // MARK: Pieces

    private static func dayPiece(_ m: NSTextCheckingResult, _ s: NSString, now: Date, math: CalendarMath) -> Piece? {
        let part = text(m, "part", s) ?? ""
        func piece(_ d: Date?, _ r: Recurrence? = nil, needsTime: Bool = false) -> Piece {
            Piece(range: m.range, kind: .day(d, r, needsTime: needsTime || !part.isEmpty), part: part)
        }
        if let every = text(m, "every", s) {
            if ["day", "tag"].contains(every) { return piece(nil, Recurrence(frequency: .daily)) }
            if ["weekday", "werktag"].contains(every) { return piece(nextWorkday(now, math), workdays) }
            guard let d = GoToDateParser.parse(shortGerman[every] ?? every, now: now, math: math) else { return nil }
            return piece(d, Recurrence(frequency: .weekly, weekdays: [math.calendar.component(.weekday, from: d)]))
        }
        // "Standup daily 9:30", "Chor dienstags 19 Uhr"
        if let often = text(m, "often", s) {
            if ["daily", "täglich"].contains(often) { return piece(nil, Recurrence(frequency: .daily), needsTime: true) }
            if ["weekdays", "werktags"].contains(often) { return piece(nextWorkday(now, math), workdays, needsTime: true) }
            guard let d = GoToDateParser.parse(String(often.dropLast()), now: now, math: math) else { return nil }
            return piece(d, Recurrence(frequency: .weekly, weekdays: [math.calendar.component(.weekday, from: d)]), needsTime: true)
        }
        if text(m, "tonight", s) != nil { return Piece(range: m.range, kind: .day(math.startOfDay(now), nil, needsTime: true), part: "night") }
        let word = text(m, "word", s) ?? text(m, "named", s), date = text(m, "date", s), short = text(m, "short", s)
        guard let d = (date ?? word ?? short.map { shortGerman[$0] ?? $0 }).flatMap({ GoToDateParser.parse($0, now: now, math: math) }) else { return nil }
        // "Monday, 2 October" that is a Friday
        if let name = text(m, "weekday", s)?.prefix(while: \.isLetter).description, let named = GoToDateParser.parse(shortGerman[name] ?? name, now: now, math: math),
           math.calendar.component(.weekday, from: named) != math.calendar.component(.weekday, from: d) { return nil }
        // "5.11." can be a version: a weekday or "am" makes it a date
        let numbers = date?.wholeMatch(of: /\d{1,2}\.\s?\d{1,2}\./) != nil && text(m, "on", s) == nil && text(m, "weekday", s) == nil
        return piece(d, needsTime: numbers || short != nil || word?.hasPrefix("in ") == true)
    }

    private static let workdays = Recurrence(frequency: .weekly, weekdays: [2, 3, 4, 5, 6])
    private static func nextWorkday(_ now: Date, _ math: CalendarMath) -> Date? {
        (0..<3).map { math.addDays(math.startOfDay(now), $0) }.first { (2...6).contains(math.calendar.component(.weekday, from: $0)) }
    }

    private static func clockPiece(_ m: NSTextCheckingResult, _ s: NSString, beside day: Piece?) -> Piece? {
        // a day before the number says it is a time: "tomorrow 12-16", not "Chapters 3-5 tomorrow"
        let led = day.map { $0.range.location < m.range.location } ?? false
        guard let a = text(m, "a", s), let first = TimeParser.parse(a), first < 1440 else { return nil }
        let b = text(m, "b", s), ap = text(m, "ap", s), bp = text(m, "bp", s), dash = text(m, "dash", s) ?? ""
        let at = text(m, "at", s) != nil, hour = text(m, "uhr", s) != nil || text(m, "buhr", s) != nil || ap != nil
        let part = day?.part ?? "", colon = a.contains(":")
        // a number is a time only when something says so
        if !led && !at && !hour && !colon && part.isEmpty {
            guard bp != nil && dash.allSatisfy({ !$0.isWhitespace }) else { return nil }
        }
        // "every Monday 9"
        let weekly = led && day?.isWeekly == true
        if !at && !hour && !colon && b == nil && part.isEmpty && !weekly { return nil }
        // "3:10 to Yuma", "John 3:16", "Scale 1:50"
        if !led && !at && !hour && a.count < 5 && (first < 7 * 60 || first % 5 != 0) { return nil }

        var starts = [first]
        if let ap { guard let t = TimeParser.parse(a + ap) else { return nil }; starts = [t] }
        else if evening.contains(part) {
            guard (5 * 60..<720).contains(first) || first >= 13 * 60 else { return nil }
            starts = [first < 720 ? first + 720 : first]
        } else if afternoon.contains(part) { starts = [first < 8 * 60 ? first + 720 : first] }
        else if has(#"\b(?:dinner|supper|drinks|abendessen|abendbrot)\b"#, s as String), first < 10 * 60, first >= 60, !a.hasPrefix("0"), bp != "am" { starts = [first + 720] }
        else if let bp { starts = [TimeParser.parse(a + bp), first].compactMap { $0 } }      // "8-9pm", "11-1pm"
        else if part.isEmpty && (1..<6).contains(first / 60) && !a.hasPrefix("0") { starts = [first + 720] }      // "at 3" is the afternoon
        func piece(_ start: Int, _ end: Int?) -> Piece { Piece(range: m.range, kind: .clock(start, end: end), bare: at && !hour && !colon, number: !at && !hour && !colon && bp == nil) }
        guard let b else { return piece(starts[0], nil) }
        guard let last = TimeParser.parse(b + (bp ?? "")) else { return nil }
        for start in starts {
            if let end = [last, bp == nil && !b.contains(":") && last <= 720 ? last + 720 : last].first(where: { $0 > start }) { return piece(start, end) }
        }
        // over midnight
        return starts[0] >= 17 * 60 && last + 1440 - starts[0] <= 14 * 60 ? piece(starts[0], last + 1440) : nil
    }

    private static func lengthPiece(_ m: NSTextCheckingResult, _ s: NSString) -> Piece? {
        let h = text(m, "h", s).flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) } ?? 0
        let n = Int(h * 60) + (Int(text(m, "hm", s) ?? text(m, "hmin", s) ?? text(m, "m", s) ?? "") ?? 0)
        // "13h" is a time in French
        let lead = text(m, "for", s) != nil
        guard (5...1440).contains(n), lead || h <= 12 else { return nil }
        return Piece(range: m.range, kind: .length(n, lead: lead))
    }

    private static let evening: Set = ["evening", "night", "abend"], afternoon: Set = ["afternoon", "nachmittag"]

    // MARK: Patterns

    private static let open = #"(?<![\p{L}\p{N}:.,/+\-–$€#])"#, close = #"(?![\p{L}\p{N}:/%€$]|[.,]\d|-\p{L})"#
    private static let germanDays = "montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonnabend|sonntag"
    private static let fullDays = "(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday|\(germanDays))"
    private static let shortDays = "(?:mon|tues?|wed|thu(?:rs?)?|fri|sat|sun|mo|di|mi|do|fr|sa|so)"
    /// Not in `GoToDateParser`: in the command menu "so" and "do" start other words.
    private static let shortGerman = ["di": "tuesday", "mi": "wednesday", "do": "thursday", "so": "sunday"]
    private static let months = "(?:jan(?:uary|uar)?|feb(?:ruary|ruar)?|mar(?:ch)?|märz?|apr(?:il)?|may|mai|june?|juni|july?|juli|aug(?:ust)?|sept?(?:ember)?|o[ck]t(?:ober)?|nov(?:ember)?|de[cz](?:ember)?)"

    private static let dayPattern = regex(open + #"(?:"#
        + #"(?:every|each|jeden)\s+(?<every>day|tag|weekday|werktag|\#(fullDays)|\#(shortDays))"#
        + #"|(?:(?<=\S\s)(?:on\s+)?(?<often>daily|täglich|weekdays|werktags|\#(fullDays)s))"#
        + #"|(?<tonight>tonight)"#
        + #"|(?<on>(?:on|am)\s+)?(?<weekday>(?:\#(fullDays)|\#(shortDays)\.?),?\s+(?:den\s+|the\s+)?)?(?<date>\d{4}-\d{2}-\d{2}|\d{1,2}\.\s?\d{1,2}\.(?:\s?\d{4})?"#
        + #"|\d{1,2}(?:st|nd|rd|th|\.)?\s+(?:of\s+)?\#(months)\b\.?(?:\s+\d{4})?|\#(months)\.?\s+\d{1,2}(?:st|nd|rd|th)?(?:,?\s+\d{4})?)"#
        + #"|(?<word>today|tomorrow|tmrw|heute|morgen|übermorgen|in\s+\d{1,2}\s+(?:days|weeks|tagen|wochen))"#
        + #"|(?:(?:on|am|kommenden)\s+)?(?:(?<named>(?:(?:next|this|nächsten|diesen)\s+)?\#(fullDays))|(?<short>\#(shortDays))\.?)"#
        + #")(?:\s*(?<part>morning|afternoon|evening|night|früh|vormittag|nachmittag|abend|(?<=\s)morgen))?"# + close)
    private static let clockPattern = regex(open + #"(?:(?<at>at\s+|um\s+|@\s*)|(?:from|von|ab)\s+)?(?<a>\d{1,2}(?:[:.]\d{2})?)(?:\s?(?<ap>pm|am(?!\s+(?:\#(germanDays)|mo|di|mi|do|fr|sa|so|\d{1,2}\.)\b)))?(?:\s?(?<uhr>uhr)(?!\s+\d{1,2}(?!\s?(?:h|std|stund|min|[.:\d]))))?"#
        + #"(?:(?<dash>\s?[-–]\s?|\s+(?:to|bis|till|until)\s+)(?<b>\d{1,2}(?:[:.]\d{2})?)(?:\s?(?<bp>[ap]m))?(?:\s?(?<buhr>uhr))?)?"# + close)
    private static let lengthPattern = regex(open + #"(?<for>(?:for|für)\s+)?(?:(?<h>\d{1,2}(?:[.,]\d{1,2})?)\s?(?:hours?|hrs?|h|stunden?|std\.?)(?:(?<hm>\d{2})|\s?(?<hmin>\d{1,2})\s?(?:minuten|minutes|mins?|m))?|(?<m>\d{1,3})\s?(?:minuten|minutes?|mins?))"# + close)
    private static let allDayPattern = regex(open + #"(?:all[ -]day|ganztägig|ganztags|den ganzen tag)"# + close)
    /// The word before a group that makes it a name or the subject of the event.
    private static let namePattern = #"(?:[&/+]\s*|['’]s\s+|(?:^|\s)(?:for|from|about|of|by|at|bei|except|without|außer|ohne|to|until|till|before|after|since|than|the|a|an|last|first|second|third|fourth|every|each|other|not|never|nicht|or|and|oder|und|it['’]?s|under|below|pace|sub|"#
        + #"für|von|vom|zum|zur|bis|vor|nach|seit|über|unter|der|die|das|den|am|jeden|letzten?r?|ersten?r?|guten|schönen?r?|"#
        + #"good|black|schwarzer|blauer|girl|man|tgi|usa|casual|freaky|manic|bloody|ruby|taco|blue|happy|holy|cyber|super|easter|palm|ash|maundy|shrove)\s+)$"#
    /// Words about time that must not stay behind in the title beside a day or time that was read. "Daily standup" may.
    private static let leftPattern = regex(#"(?<![\p{L}\p{N}])(?:every|each|jede[nrsm]?|alle\s+\d+|yesterday|gestern|today|tomorrow|tonight|heute|morgen|übermorgen|\#(fullDays)s?|\#(shortDays)\.?\s?[-–/].*"#
        + #"|(?:next|last|this|am|nächste[nrs]?|letzte[nrs]?|diese[nrs]?)\s+(?:weekend|week|month|year|wochenende|woche|monat|jahr)|in\s+\p{L}+\s+(?:days|weeks|tagen|wochen)"#
        + #"|\d{1,2}/\d{1,2}|\d{1,2}(?:st|nd|rd|th)|am\s+\d{1,2}\.|\d{1,2}\.?\s+\#(months)|\#(months)\s+\d{1,2}|\d{1,2}:\d{2}|\d{1,2}\s?pm|uhr|noon|midnight|mitternacht"#
        + #"|morgens|vormittags|mittags|nachmittags|abends|nachts|gmt|utc|[cmp][es]t|e[sd]t|cest|mez|mesz"#
        + #"|(?<=\S\s{1,3})(?:daily|weekly|monthly|yearly|täglich|wöchentlich|monatlich|jährlich|immer))(?![\p{L}\p{N}])"#)

    private static func regex(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
    private static func find(_ r: NSRegularExpression, _ s: NSString) -> [NSTextCheckingResult] {
        r.matches(in: s as String, range: NSRange(location: 0, length: s.length))
    }
    private static func has(_ p: String, _ s: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
    private static func text(_ m: NSTextCheckingResult, _ name: String, _ s: NSString) -> String? {
        let r = m.range(withName: name)
        return r.location == NSNotFound ? nil : s.substring(with: r).lowercased()
    }
    /// Only spaces or a comma between them.
    private static func touch(_ a: NSRange, _ b: NSRange, _ s: NSString) -> Bool {
        let (l, r) = a.location <= b.location ? (a, b) : (b, a), gap = r.location - NSMaxRange(l)
        return gap >= 0 && s.substring(with: NSRange(location: NSMaxRange(l), length: gap)).allSatisfy { $0.isWhitespace || $0 == "," }
    }
}
