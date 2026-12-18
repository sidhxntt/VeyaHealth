import Foundation

/// The pure checks behind reading a document on this iPhone: a long report's text made ready to read, the report's
/// own date in its text, whether values the on-device model wrote are really on the page, and whether a document
/// repeats one already here.

// MARK: - A long report's text

/// The same as the server's reader (server/app/services/documents/text.py). A lab report of 20 or 30 pages is
/// mostly the same few lines again and again (the lab's letterhead, the patient block, the column titles, a method
/// under every result) and paragraphs of prose (what each test means, terms, risk tables written out). `clean` keeps
/// the results: a line that repeats on many pages is kept once, where it first appears, and prose is left out (a line
/// with a date in it, however long, is the report's own details and stays). `parts` cuts what's left on page
/// boundaries into pieces the on-device model can read one at a time.
enum DocumentText {
    /// A line with this many words is prose, never a result row.
    static let proseWords = 14

    private static let dated = try! NSRegularExpression(pattern:
        #"\b\d{1,2}[/\-. ](?:\d{1,2}|[A-Za-z]{3,9})[/\-., ]+\d{2,4}\b|\b[A-Za-z]{3,9}\.? \d{1,2}(?:st|nd|rd|th)?,? \d{4}\b"#
        + #"|\b\d{4}-\d{1,2}-\d{1,2}\b"#)

    /// A result row: a name, then its value among the first few words ("LDL Cholesterol 142 mg/dL Optimal: <100 Near
    /// Optimal: 100-129 ..."). However long its reference range runs on, such a line is a result, never prose. A
    /// sentence with a number in it ("... following 9 to 12 hours of fasting ...") is mostly plain lowercase words; a
    /// result row is mostly names, numbers and units, so a line where half the words or more are plain is still prose.
    /// The same as `starts_with_result` in server/app/services/documents/text.py.
    private static let valueWord = try! NSRegularExpression(pattern: #"^[<>]?\d+(?:[.,]\d+)*$"#)
    private static let plainWord = try! NSRegularExpression(pattern: #"^[a-z]+[,.;:]?$"#)

    static func startsWithResult(_ line: String) -> Bool {
        let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
        let plain = words.filter { plainWord.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil }.count
        if plain * 2 >= words.count { return false }
        for (index, word) in words.prefix(8).enumerated() where index > 0 {
            let text = String(word)
            if valueWord.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil { return true }
        }
        return false
    }

    /// How many pages a line has to be on to count as the report's furniture: both of two, a third of more (at least
    /// three, so a result printed twice, in a summary and in its table, is never taken for furniture).
    static func repeatsAt(pages: Int) -> Int { pages == 2 ? 2 : max(3, Int((Double(pages) / 3).rounded(.up))) }

    static func clean(_ pages: [String], prose: Bool = true) -> [String] {
        let lines = pages.map { $0.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        var onPages: [String: Int] = [:]
        for page in lines {
            for key in Set(page.map(key)) { onPages[key, default: 0] += 1 }
        }
        let furniture = repeatsAt(pages: pages.count)
        var seen: Set<String> = []
        return lines.map { page in
            let kept = page.filter { line in
                let id = key(line)
                if pages.count > 1, onPages[id, default: 0] >= furniture, seen.contains(id) { return false }
                if prose, line.split(separator: " ").count >= proseWords, !isDated(line), !startsWithResult(line) { return false }
                return true
            }
            seen.formUnion(page.map(key))
            return kept.joined(separator: "\n")
        }
    }

    /// The pages in parts of at most `limit` characters, each page marked ("[Page 3]"), never split unless one page
    /// alone is longer than a part. Empty pages are skipped.
    static func parts(_ pages: [String], limit: Int) -> [String] {
        var parts: [String] = []
        var current = ""
        for (index, page) in pages.enumerated() where !page.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let block = "[Page \(index + 1)]\n\(page)"
            let pieces = block.count <= limit ? [block] : split(block, limit: limit)
            for piece in pieces {
                if !current.isEmpty, current.count + 2 + piece.count > limit {
                    parts.append(current)
                    current = ""
                }
                current = current.isEmpty ? piece : current + "\n\n" + piece
            }
        }
        if !current.isEmpty { parts.append(current) }
        return parts
    }

    private static func split(_ block: String, limit: Int) -> [String] {
        var pieces: [String] = []
        var current = ""
        for line in block.split(whereSeparator: \.isNewline).map({ String($0.prefix(limit)) }) {
            if !current.isEmpty, current.count + 1 + line.count > limit {
                pieces.append(current)
                current = ""
            }
            current = current.isEmpty ? line : current + "\n" + line
        }
        if !current.isEmpty { pieces.append(current) }
        return pieces
    }

    private static func key(_ line: String) -> String {
        line.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func isDated(_ line: String) -> Bool {
        dated.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) != nil
    }
}

// MARK: - Report date

/// The date a report or prescription was written, found in its text. The same rules as the server's reader
/// (server/app/services/documents/extract.py): numbers are day/month (India) unless only month/day can be right
/// (US); a date named as the report's ("Reported", "Date:") wins; dates of birth, expiries and follow-ups are
/// skipped, and so is anything in the future or before 1950.
enum ReportDate {
    private static let pattern = try! NSRegularExpression(pattern:
        #"(\d{4})-(\d{1,2})-(\d{1,2})"#
        + #"|(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{4}|\d{2})\b"#
        + #"|(\d{1,2})(?:st|nd|rd|th)?[ \-/]+([A-Za-z]{3,9})[ \-,./]+(\d{4})"#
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

    /// A result in words is kept when a line of the text names its test and says that result.
    static func findings(_ findings: [LabFinding], in text: String) -> [LabFinding] {
        let lines = text.split(whereSeparator: \.isNewline).map { normalized(String($0)) }
        var seen: Set<String> = []
        return findings.compactMap { finding in
            let test = normalized(finding.test)
            let result = normalized(finding.result)
            guard test.count >= 2, !result.isEmpty, !seen.contains(test),
                  let line = lines.first(where: { $0.contains(test) && $0.contains(result) }) else { return nil }
            seen.insert(test)
            var checked = finding
            if let expected = finding.expected, !line.contains(normalized(expected)) { checked.expected = nil }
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
