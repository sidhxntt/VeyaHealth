import Foundation
import SwiftData

/// A scanned or imported prescription or lab report. Page images live on disk
/// under `fileID` (see `DocumentStore`); this holds what was read from them.
@Model
final class MedicalDocument {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    /// A newer app's fields from the last pull, kept to send back (SyncRecords › SyncUnknown).
    var syncUnknown: String = ""
    var fileID: UUID
    var kindID: String
    var sourceID: String
    var categoryID: String
    var title: String
    var summary: String
    var extractedText: String
    /// The document's own date: when it was added at first, then the report's or prescription's date once that's
    /// read (or set by hand, `dateSourceID`). Trends, period reports, the Health Profile and a prescription's end
    /// all go by it, so last year's report scanned today counts as last year's.
    var createdAt: Date
    var pageCount: Int
    /// True while the text is being read and summarised.
    var isProcessing: Bool
    /// True when `title`, `summary` and the category came from Care+.
    var isAISummary: Bool
    /// Lab reports: each result as numbers, JSON-encoded `[LabValue]`. Added for
    /// the Health Profile; empty for older documents and prescriptions.
    var resultsJSON: String = ""
    /// Prescriptions: each medicine or treatment, JSON-encoded `[PrescribedItem]`.
    var itemsJSON: String = ""
    /// When it was added here (the scan); nil for documents from before the report date was kept apart.
    var addedAt: Date?
    /// Where `createdAt` came from: "added" (the scan), "read" (from the document) or "edited" (set by hand,
    /// which a later reading never replaces).
    var dateSourceID: String = "added"
    /// The lab or doctor, when it was read.
    var issuer: String = ""
    /// Someone else's report (a family member's): kept here, but left out of the Health Profile and trends.
    var isSomeoneElse: Bool = false
    /// The `syncID` of an earlier document this one repeats (the same file, or the same date, lab and values).
    /// A copy isn't counted twice, unless the person says it isn't one (`countsAnyway`).
    var duplicateOf: String = ""
    var countsAnyway: Bool = false
    /// Why it couldn't be read ("" when it could): shown with a way to try again.
    var readFailure: String = ""
    /// Waiting for Veya Health's servers to read it (this iPhone couldn't, or stopped waiting): the result is
    /// fetched later (`SyncEngine.collectReadings`) and filled in.
    var awaitingServer: Bool = false
    /// What wasn't read ("Only the first 10 of 14 pages were read."), one note per line.
    var readingNote: String = ""
    /// True once the values were corrected by hand: a reading that arrives later doesn't replace them.
    var valuesEdited: Bool = false
    /// SHA-256 of the pages as saved, to spot the same file added twice.
    var contentHash: String = ""
    /// Lab reports: results that are words, not numbers ("Non reactive", "Negative"), JSON-encoded `[LabFinding]`.
    /// Kept apart from `results`, which are numbers for trends.
    var findingsJSON: String = ""

    init(kind: DocumentKind, source: DocumentSource, pageCount: Int, createdAt: Date = .now) {
        self.fileID = UUID()
        self.kindID = kind.rawValue
        self.sourceID = source.rawValue
        self.categoryID = DocumentCategory.other.rawValue
        self.title = ""
        self.summary = ""
        self.extractedText = ""
        self.createdAt = createdAt
        self.addedAt = createdAt
        self.pageCount = pageCount
        self.isProcessing = true
        self.isAISummary = false
    }

    enum DateSource: String { case added, read, edited }

    var dateSource: DateSource { DateSource(rawValue: dateSourceID) ?? .added }

    /// Sets the document's date to a calendar day (noon, so it stays that day nearby in any time zone). A date read
    /// from the document never replaces one set by hand.
    func setDate(_ day: Date, from source: DateSource, calendar: Calendar = .current) {
        if source == .read && dateSource == .edited { return }
        if addedAt == nil { addedAt = createdAt }
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        createdAt = calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: 12)) ?? day
        dateSourceID = source.rawValue
    }

    /// A short line for lists when something about it needs saying, nil otherwise.
    var listStatus: String? {
        if isProcessing { return nil }
        if !readFailure.isEmpty { return "Couldn't read this · Try again" }
        if awaitingServer { return "Still being read" }
        if isSomeoneElse { return "Someone else's · not in your trends" }
        if isCopy { return "A copy · counted once" }
        let unsure = items.filter(\.unsure).count
        if unsure > 0 { return unsure == 1 ? "Check 1 medicine" : "Check \(unsure) medicines" }
        return nil
    }

    /// Whether this is a copy of an earlier document that's still here.
    var isCopy: Bool { !duplicateOf.isEmpty && !countsAnyway }

    var kind: DocumentKind { DocumentKind(rawValue: kindID) ?? .prescription }
    var source: DocumentSource { DocumentSource(rawValue: sourceID) ?? .scan }
    var category: DocumentCategory { DocumentCategory.resolve(categoryID, kind: kind) }
    var displayTitle: String { title.isEmpty ? kind.singular : title }

    var results: [LabValue] {
        get { (try? JSONDecoder().decode([LabValue].self, from: Data(resultsJSON.utf8))) ?? [] }
        set { resultsJSON = (try? String(data: JSONEncoder().encode(newValue), encoding: .utf8)) ?? "" }
    }

    var items: [PrescribedItem] {
        get { (try? JSONDecoder().decode([PrescribedItem].self, from: Data(itemsJSON.utf8))) ?? [] }
        set { itemsJSON = (try? String(data: JSONEncoder().encode(newValue), encoding: .utf8)) ?? "" }
    }

    var findings: [LabFinding] {
        get { (try? JSONDecoder().decode([LabFinding].self, from: Data(findingsJSON.utf8))) ?? [] }
        set { findingsJSON = newValue.isEmpty ? "" : (try? String(data: JSONEncoder().encode(newValue), encoding: .utf8)) ?? "" }
    }

    /// For prescriptions: the day the longest-running item ends (counted from the prescription's date), or nil if
    /// any is ongoing.
    var endDate: Date? {
        let lengths = items.map(\.days)
        guard !lengths.isEmpty, !lengths.contains(where: { $0 == nil }) else { return nil }
        return Day.calendar.date(byAdding: .day, value: lengths.compactMap { $0 }.max() ?? 0, to: createdAt)
    }
}

extension Array where Element == MedicalDocument {
    /// The documents that count as this person's own records, for trends, period reports, the Health Profile,
    /// checks and Care+: read (not still reading), not someone else's, and not a copy of another one here.
    var counted: [MedicalDocument] {
        let ids = Set(map(\.syncID))
        return filter { !$0.isProcessing && !$0.isSomeoneElse && !($0.isCopy && ids.contains($0.duplicateOf) && $0.duplicateOf != $0.syncID) }
    }
}

extension MedicalDocument {
    /// The fields added for reading documents well (report date, whose it is, copies, what's still to be read),
    /// in the sync payload next to the rest (`SyncRecords.payload(_: MedicalDocument)` merges them in).
    var syncFields: JSON {
        ["addedAt": addedAt.map(WireDate.string) ?? NSNull(), "dateSourceID": dateSourceID, "issuer": issuer,
         "isSomeoneElse": isSomeoneElse, "duplicateOf": duplicateOf, "countsAnyway": countsAnyway, "readFailure": readFailure,
         "awaitingServer": awaitingServer, "readingNote": readingNote, "valuesEdited": valuesEdited, "contentHash": contentHash,
         "findingsJSON": findingsJSON]
    }

    /// Takes those fields from a pulled payload (`SyncRecords.apply`); a field an older app didn't send is left as it is.
    func applySyncFields(_ raw: JSON) {
        if raw.keys.contains("addedAt") { addedAt = WireDate.date(raw["addedAt"]) }
        dateSourceID = raw["dateSourceID"] as? String ?? dateSourceID
        issuer = raw["issuer"] as? String ?? issuer
        isSomeoneElse = raw["isSomeoneElse"] as? Bool ?? isSomeoneElse
        duplicateOf = raw["duplicateOf"] as? String ?? duplicateOf
        countsAnyway = raw["countsAnyway"] as? Bool ?? countsAnyway
        readFailure = raw["readFailure"] as? String ?? readFailure
        awaitingServer = raw["awaitingServer"] as? Bool ?? awaitingServer
        readingNote = raw["readingNote"] as? String ?? readingNote
        valuesEdited = raw["valuesEdited"] as? Bool ?? valuesEdited
        contentHash = raw["contentHash"] as? String ?? contentHash
        findingsJSON = raw["findingsJSON"] as? String ?? findingsJSON
    }
}

/// One lab result: a test, its value and unit, and the reference range.
struct LabValue: Codable, Hashable, Identifiable, Sendable {
    var test: String
    var value: Double
    var unit: String
    var low: Double?
    var high: Double?

    var id: String { test }

    enum Flag: String, Sendable { case low, normal, high }

    var flag: Flag {
        if let low, value < low { return .low }
        if let high, value > high { return .high }
        return .normal
    }

    /// The same test across reports: lowercased, without common filler words.
    var key: String { LabValue.key(for: test) }

    static func key(for test: String) -> String {
        var key = test.lowercased()
        for word in [" cholesterol", " (sgpt)", " (sgot)", "25-oh ", ", total"] { key = key.replacingOccurrences(of: word, with: "") }
        return key.trimmingCharacters(in: .whitespaces)
    }

    /// "118 mg/dL".
    var display: String {
        let number = value.rounded() == value ? value.formatted(.number.precision(.fractionLength(0))) : value.formatted(.number.precision(.fractionLength(1)))
        return "\(number) \(unit)"
    }

    /// "< 100", "30–100", "> 40".
    var range: String {
        switch (low, high) {
        case let (low?, high?): "\(low.formatted())–\(high.formatted())"
        case let (nil, high?): "< \(high.formatted())"
        case let (low?, nil): "> \(low.formatted())"
        default: ""
        }
    }
}

/// A lab result that's a word or a sign, not a number: "Non reactive", "Negative", "Pale yellow", "1-2 /hpf", with
/// what's expected when the report says.
struct LabFinding: Codable, Hashable, Identifiable, Sendable {
    var test: String
    var result: String
    var expected: String?

    var id: String { test }

    /// The report prints what's expected and this isn't it ("Reactive" where "Non reactive" is expected).
    var isUnexpected: Bool {
        guard let expected, !expected.isEmpty else { return false }
        return ReadingCheck.normalized(expected) != ReadingCheck.normalized(result)
    }
}

/// One medicine or treatment on a prescription.
struct PrescribedItem: Codable, Hashable, Identifiable, Sendable {
    var name: String
    var dose: String
    /// Nil when it's ongoing.
    var days: Int?
    /// Part of it was hard to read (handwriting): shown with "Check", until it's corrected or confirmed.
    var unsure = false
    /// What couldn't be read clearly ("the strength"), when `unsure`.
    var unclear = ""

    var id: String { name }

    init(name: String, dose: String, days: Int?, unsure: Bool = false, unclear: String = "") {
        self.name = name
        self.dose = dose
        self.days = days
        self.unsure = unsure
        self.unclear = unclear
    }

    private enum CodingKeys: String, CodingKey { case name, dose, days, unsure, unclear }

    /// Medicines saved before `unsure` existed read as sure.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        dose = try container.decodeIfPresent(String.self, forKey: .dose) ?? ""
        days = try container.decodeIfPresent(Int.self, forKey: .days)
        unsure = try container.decodeIfPresent(Bool.self, forKey: .unsure) ?? false
        unclear = try container.decodeIfPresent(String.self, forKey: .unclear) ?? ""
    }
}

enum DocumentKind: String, CaseIterable, Identifiable, Hashable {
    case prescription, labReport

    var id: Self { self }

    var singular: String { self == .prescription ? "Prescription" : "Lab Report" }
    var plural: String { self == .prescription ? "Prescriptions" : "Lab Reports" }

    /// "Your\nPrescriptions"
    var recordsTitle: String { "Your \(plural)" }
    var trendsTitle: String { self == .prescription ? "Your Prescription Trends" : "Your Lab Report Trends" }
    var captureTitle: String { self == .prescription ? "Scan Your Prescription" : "Upload Your Lab Report" }
    var introLine: String { "Log your \(plural.lowercased()) to get\nprecise insight" }
}

enum DocumentSource: String, CaseIterable, Identifiable {
    case scan, photos, files

    var id: Self { self }
    var title: String {
        switch self {
        case .scan: "Scanned"
        case .photos: "Photos"
        case .files: "Files"
        }
    }
}
