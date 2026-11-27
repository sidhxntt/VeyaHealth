import Foundation
import SwiftData

/// A scanned or imported prescription or lab report. Page images live on disk
/// under `fileID` (see `DocumentStore`); this holds what was read from them.
@Model
final class MedicalDocument {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    var fileID: UUID
    var kindID: String
    var sourceID: String
    var categoryID: String
    var title: String
    var summary: String
    var extractedText: String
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

    init(kind: DocumentKind, source: DocumentSource, pageCount: Int, createdAt: Date = .now) {
        self.fileID = UUID()
        self.kindID = kind.rawValue
        self.sourceID = source.rawValue
        self.categoryID = DocumentCategory.other.rawValue
        self.title = ""
        self.summary = ""
        self.extractedText = ""
        self.createdAt = createdAt
        self.pageCount = pageCount
        self.isProcessing = true
        self.isAISummary = false
    }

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

    /// For prescriptions: the day the longest-running item ends, or nil if any is ongoing.
    var endDate: Date? {
        let lengths = items.map(\.days)
        guard !lengths.isEmpty, !lengths.contains(where: { $0 == nil }) else { return nil }
        return Calendar.current.date(byAdding: .day, value: lengths.compactMap { $0 }.max() ?? 0, to: createdAt)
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

/// One medicine or treatment on a prescription.
struct PrescribedItem: Codable, Hashable, Identifiable, Sendable {
    var name: String
    var dose: String
    /// Nil when it's ongoing.
    var days: Int?

    var id: String { name }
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
