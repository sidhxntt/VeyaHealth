import Foundation

/// The pure checks behind reading a document on this iPhone: the report's own date in its text, whether values
/// the on-device model wrote are really on the page, and whether a document repeats one already here.

// MARK: - Report date

/// The date a report or prescription was written, found in its text. The same rules as the server's reader
/// (server/app/services/documents/extract.py): numbers are day/month (India) unless only month/day can be right
/// (US); a date named as the report's ("Reported", "Date:") wins; dates of birth, expiries and follow-ups are
/// skipped, and so is anything in the future or before 1950.
enum ReportDate {
    private static let pattern = try! NSRegularExpression(pattern:
        #"(\d{4})-(\d{1,2})-(\d{1,2})"#
        + #"|(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{4}|\d{2})\b"#
        + #"|(\d{1,2})(?:st|nd|rd|th)?[ \-]+([A-Za-z]{3,9})[ \-,.]+(\d{4})"#
        + #"|([A-Za-z]{3,9})\.?[ \-]+(\d{1,2})(?:st|nd|rd|th)?,?[ \-]+(\d{4})"#)
    private static let words = try! NSRegularExpression(pattern:
        #"\b(?:(birth|dob|d\.o\.b|born|age|expiry|exp|valid|next visit|follow[- ]?up|review)"#
        + #"|(report(?:ed)?|collect(?:ed|ion)|sample|received|registered|issued|date))\b"#, options: .caseInsensitive)
    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    /// The date as year, month and day; nil when there isn't one.
    static func find(in text: String, today: Date = .now, calendar: Calendar = .current) -> DateComponents? {
        let latest = calendar.dateComponents([.year, .month, .day], from: today)
        var named: [DateComponents] = []
        var others: [DateComponents] = []
        for line in text.split(whereSeparator: \.isNewline).map(String.init) {
            let ns = line as NSString
            var start = 0
            for match in pattern.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
                let before = NSRange(location: start, length: max(0, match.range.location - start))
                let word = words.matches(in: line, range: before).last
                start = match.range.location + match.range.length
                guard let date = parse(match, in: ns, calendar: calendar), isPlausible(date, latest: latest) else { continue }
                if let word, word.range(at: 1).location != NSNotFound { continue }
                if let word, word.range(at: 2).location != NSNotFound { named.append(date) } else { others.append(date) }
            }
        }
        return named.first ?? others.first
    }

    private static func parse(_ match: NSTextCheckingResult, in line: NSString, calendar: Calendar) -> DateComponents? {
        func group(_ index: Int) -> String? {
            let range = match.range(at: index)
            return range.location == NSNotFound ? nil : line.substring(with: range)
        }
        func month(_ name: String) -> Int? { months.firstIndex(of: String(name.lowercased().prefix(3))).map { $0 + 1 } }
        var parts: (year: Int, month: Int, day: Int)?
        if let year = group(1).flatMap(Int.init), let month = group(2).flatMap(Int.init), let day = group(3).flatMap(Int.init) {
            parts = (year, month, day)
        } else if let first = group(4).flatMap(Int.init), let second = group(5).flatMap(Int.init), var year = group(6).flatMap(Int.init) {
            if year < 100 { year += 2000 }
            parts = second <= 12 ? (year, second, first) : (year, first, second)
        } else if let day = group(7).flatMap(Int.init), let name = group(8), let month = month(name), let year = group(9).flatMap(Int.init) {
            parts = (year, month, day)
        } else if let name = group(10), let month = month(name), let day = group(11).flatMap(Int.init), let year = group(12).flatMap(Int.init) {
            parts = (year, month, day)
        }
        guard let parts else { return nil }
        let components = DateComponents(year: parts.year, month: parts.month, day: parts.day)
        // A real day: not 31 April.
        guard components.isValidDate(in: calendar) else { return nil }
        return components
    }

    private static func isPlausible(_ date: DateComponents, latest: DateComponents) -> Bool {
        let value = [date.year ?? 0, date.month ?? 0, date.day ?? 0]
        let limit = [latest.year ?? 0, latest.month ?? 0, latest.day ?? 0]
        return (date.year ?? 0) >= 1950 && value.lexicographicallyPrecedes(limit) || value == limit
    }
}

// MARK: - On-device values

/// What the on-device model wrote is kept only when the page backs it up: a small model can slip a digit or
/// invent a row, so every value has to be on a line of the text that also names its test (or, for a medicine, its
/// name has to be in the text). A range limit that isn't on that line is dropped, the value kept.
enum ReadingCheck {
    static func results(_ results: [LabValue], in text: String) -> [LabValue] {
        let lines = text.split(whereSeparator: \.isNewline).map { normalized(String($0)) }
        var seen: Set<String> = []
        return results.compactMap { result in
            let test = normalized(result.test)
            guard test.count >= 2, result.value.isFinite, !seen.contains(result.key) else { return nil }
            guard let line = lines.first(where: { $0.contains(test) && contains(number: result.value, in: $0) }) else { return nil }
            seen.insert(result.key)
            var checked = result
            if let low = result.low, !contains(number: low, in: line) { checked.low = nil }
            if let high = result.high, !contains(number: high, in: line) { checked.high = nil }
            return checked
        }
    }

    static func items(_ items: [PrescribedItem], in text: String) -> [PrescribedItem] {
        let page = normalized(text)
        return items.filter { item in
            // The medicine's first word (its name, without the strength) has to be written there.
            guard let name = item.name.split(separator: " ").first.map({ normalized(String($0)) }), name.count >= 3 else { return false }
            return page.contains(name)
        }
    }

    /// Lowercased, with runs of spaces made one.
    static func normalized(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Whether `number` is written in `line` as a number on its own ("6.4", "134", "6.40"), not inside another.
    static func contains(number: Double, in line: String) -> Bool {
        let regex = try! NSRegularExpression(pattern: #"(?<![\d.])\d+(?:[.,]\d+)?(?![\d])"#)
        let ns = line as NSString
        return regex.matches(in: line, range: NSRange(location: 0, length: ns.length)).contains { match in
            let written = ns.substring(with: match.range).replacingOccurrences(of: ",", with: ".")
            guard let value = Double(written) else { return false }
            return abs(value - number) < 0.0001
        }
    }
}

// MARK: - Copies

/// Whether a document repeats one already here: the same file (the pages' hash), or the same report (same kind,
/// same date, the same lab when both say, and the same values, or for a prescription the same medicines).
enum DocumentDuplicates {
    /// What a document is compared by.
    struct Fingerprint: Equatable {
        var kind: DocumentKind
        var contentHash: String
        var day: DateComponents?
        var issuer: String
        var values: Set<String>

        init(kind: DocumentKind, contentHash: String, day: DateComponents?, issuer: String, values: Set<String>) {
            self.kind = kind
            self.contentHash = contentHash
            self.day = day
            self.issuer = issuer
            self.values = values
        }

        @MainActor
        init(_ document: MedicalDocument, calendar: Calendar = .current) {
            let values = document.kind == .labReport
                ? Set(document.results.map { "\($0.key)=\($0.value)" })
                : Set(document.items.map { ReadingCheck.normalized($0.name) })
            self.init(
                kind: document.kind,
                contentHash: document.contentHash,
                day: document.dateSource == .added ? nil : calendar.dateComponents([.year, .month, .day], from: document.createdAt),
                issuer: ReadingCheck.normalized(document.issuer),
                values: values
            )
        }
    }

    static func isCopy(_ a: Fingerprint, of b: Fingerprint) -> Bool {
        guard a.kind == b.kind else { return false }
        if !a.contentHash.isEmpty && a.contentHash == b.contentHash { return true }
        guard let day = a.day, day == b.day, !a.values.isEmpty, a.values == b.values else { return false }
        return a.issuer.isEmpty || b.issuer.isEmpty || a.issuer == b.issuer
    }

    /// The earliest other document (added before it) that `document` repeats, if any.
    @MainActor
    static func original(of document: MedicalDocument, among documents: [MedicalDocument]) -> MedicalDocument? {
        let mine = Fingerprint(document)
        let added = document.addedAt ?? document.createdAt
        return documents
            .filter { $0.syncID != document.syncID && !$0.isProcessing && !$0.isCopy && ($0.addedAt ?? $0.createdAt) <= added }
            .sorted { ($0.addedAt ?? $0.createdAt) < ($1.addedAt ?? $1.createdAt) }
            .first { isCopy(mine, of: Fingerprint($0)) }
    }
}
