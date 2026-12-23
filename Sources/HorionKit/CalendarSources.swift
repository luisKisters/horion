import Foundation

/// Which calendars and events are the same thing seen twice: through macOS and through Google, or through two Google accounts.
public enum CalendarSources {
    /// A macOS account is the copy of the Google account `address`: it is named after the address, or (macOS often names it just
    /// "Google") it has the calendar named after the address and no calendar that Google does not know.
    public static func isCopy(_ a: CalendarAccount, ofGoogle address: String, titles: Set<String>) -> Bool {
        if a.name.lowercased() == address.lowercased() { return true }
        let own = Set(a.calendars.map { $0.title.lowercased() })
        return own.contains(address.lowercased()) && own.isSubset(of: Set(titles.map { $0.lowercased() }))
    }

    /// EventKit writes a changed occurrence as "<iCalUID>/RID=<time>"; Google gives every occurrence the plain iCalUID.
    public static func sharedID(_ external: String?) -> String? {
        guard let external, let r = external.range(of: "/RID=") else { return external }
        return String(external[..<r.lowerBound])
    }

    /// The addresses of the Google accounts among the accounts macOS knows, to fill in on Google's sign-in page. Google names the
    /// main calendar after the address; an account called only "Google" shows its address there.
    public static func googleAddresses(_ accounts: [CalendarAccount]) -> [String] {
        var out: [String] = []
        for a in accounts {
            let name = a.name.lowercased()
            let mails = a.calendars.filter { $0.isWritable && isAddress($0.title) }.map { $0.title.lowercased() }
            if isAddress(name) {
                if name.hasSuffix("@gmail.com") || name.hasSuffix("@googlemail.com") || mails.contains(name) { out.append(name) }
            } else if name.contains("google") || name.contains("gmail") { out += mails }
        }
        return out.enumerated().filter { out.firstIndex(of: $0.element) == $0.offset }.map(\.element)
    }

    private static func isAddress(_ s: String) -> Bool {
        let p = s.split(separator: "@", omittingEmptySubsequences: false)
        return p.count == 2 && !p[0].isEmpty && p[1].contains(".") && !s.contains(" ") && !p[1].contains("calendar.google.com")
    }
}

public enum Invitations {
    /// Invitations I have not answered, soonest first: not over yet, sent by someone else, one per series (its next occurrence).
    public static func open(_ events: [CalendarEvent], now: Date) -> [CalendarEvent] {
        var series: Set<String> = []
        return events.filter { $0.status == .needsAction && $0.end > now && !$0.iAmOrganizer && $0.attendees.contains(where: \.isMe) }
            .sorted { $0.start != $1.start ? $0.start < $1.start : $0.id < $1.id }
            .filter { $0.seriesID.map { series.insert($0).inserted } ?? true }
    }
}
