import Foundation
import SwiftData
import Vision
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Reads a document: the text on this iPhone (a PDF page's own text when it came from a PDF, Vision's OCR otherwise),
/// cleaned of what a long report repeats on every page (`DocumentText`), then, with Apple Intelligence, a title,
/// category and summary and the values themselves (lab results or the medicine list), checked against the text
/// (`ReadingCheck`) so a slip of the small model never reaches trends.
///
/// Veya Health's servers read the pages (`SyncEngine.readOnServer`) when this iPhone can't find the values, when a
/// report is longer than the on-device model reads at once (the server reads all of it, in parts), and for every
/// prescription (often handwritten, which OCR misreads: the server looks at the pages themselves and marks what it
/// couldn't read, for the person to check). Until then, or without the server, a long report is read here in parts.
/// A reading that takes longer than the wait is fetched later (`SyncEngine.collectReadings`) and filled in.
///
/// Nothing stays on "Reading…": a reading cut short (the app closed or crashed) starts again the next time the
/// app or the document is opened (`resumeUnfinished`), and one that finds nothing says so, with a way to try again.
@MainActor
enum DocumentProcessor {
    /// Documents (by `syncID`) being read right now, so one isn't read twice at once.
    private static var running: Set<String> = []

    static let unreadable = "Couldn't read this. Try a sharper photo in good light."
    static let notMedical = "This doesn't look like a prescription or a lab report."

    static func isReading(_ document: MedicalDocument) -> Bool { running.contains(document.syncID) }

    /// Reads one document, or reads it again (Try again).
    static func process(_ document: MedicalDocument) async {
        let id = document.syncID
        guard let context = document.modelContext, !running.contains(id) else { return }
        running.insert(id)
        defer { running.remove(id) }
        let fileID = document.fileID
        let kind = document.kind
        let pages = DocumentStore.pageData(for: fileID, count: document.pageCount)
        guard !pages.isEmpty else {
            // The pages aren't on this iPhone (another one is reading it, or they haven't downloaded yet).
            return
        }
        document.isProcessing = true
        document.readFailure = ""
        if document.contentHash.isEmpty { document.contentHash = DocumentStore.hash(of: pages) }
        let layers = DocumentStore.pageTexts(for: fileID, count: pages.count)
        try? context.save()

        let pageTexts = await DocumentReader.recognizeText(in: pages, layers: layers)
        let cleaned = DocumentText.clean(pageTexts, prose: kind == .labReport)
        let text = cleaned.filter { !$0.isEmpty }.joined(separator: "\n\n")
        // The on-device model reads a few pages at once: a longer report isn't cut short, it's read in parts.
        let whole = text.count <= DocumentReader.deviceLimit
        let digest = await DocumentReader.digest(of: text, kind: kind)
        let values = digest == nil || !whole ? nil : await DocumentReader.values(in: text, kind: kind)

        // Deleted while it was being read: nothing to write to.
        guard let document = find(id, in: context) else { return }
        document.extractedText = text
        if let day = ReportDate.find(in: text), let date = Day.calendar.date(from: day) {
            document.setDate(date, from: .read)
        }
        if let digest {
            document.title = digest.title
            document.summary = digest.summary
            document.categoryID = digest.category.rawValue
            document.issuer = digest.issuer
            document.isAISummary = true
        }
        if let values, !document.valuesEdited { use(values, on: document) }

        if digest?.isMedical == false {
            document.readFailure = notMedical
        } else if !hasValues(document) || !whole || kind == .prescription {
            // Veya Health's servers read the pages: this iPhone didn't find the values, the report is longer than
            // the on-device model reads at once, or it's a prescription (read from its pictures there).
            let reading = await SyncEngine.shared.readOnServer(document)
            guard let document = find(id, in: context) else { return }
            switch reading {
            case let .read(read):
                apply(read, to: document, in: context)
            case .waiting:
                document.awaitingServer = true
                await readInParts(cleaned, whole: whole, digest: digest, into: document)
            case let .failed(message):
                await readInParts(cleaned, whole: whole, digest: digest, into: document)
                if !hasValues(document) && digest == nil { document.readFailure = message }
            case .off:
                await readInParts(cleaned, whole: whole, digest: digest, into: document)
                if text.isEmpty { document.readFailure = unreadable }
            }
        }
        finish(id, text: text, in: context)
    }

    /// Values read on this iPhone, unless they were corrected by hand.
    private static func use(_ values: DocumentReader.Values, on document: MedicalDocument) {
        guard !document.valuesEdited else { return }
        if document.kind == .labReport, !values.results.isEmpty || !values.findings.isEmpty {
            document.results = values.results
            document.findings = values.findings
        }
        if document.kind == .prescription, !values.items.isEmpty { document.items = values.items }
    }

    /// A long lab report the server isn't reading (yet): read here, a few pages at a time, so there's something to
    /// see now. The server's reading replaces it when it comes.
    private static func readInParts(_ pages: [String], whole: Bool, digest: DocumentReader.Digest?,
                                    into document: MedicalDocument) async {
        guard document.kind == .labReport, !whole, digest != nil, !hasValues(document) else { return }
        let id = document.syncID
        let values = await DocumentReader.values(inParts: pages, kind: .labReport)
        guard let values, let context = document.modelContext, let document = find(id, in: context) else { return }
        use(values, on: document)
    }

    /// What's left once a reading is over: a rough title, the copy check, and saving.
    private static func finish(_ id: String, text: String, in context: ModelContext) {
        guard let document = find(id, in: context) else { return }
        if document.title.isEmpty { document.title = firstLine(of: text) ?? "" }
        if text.isEmpty && !hasValues(document) && !document.awaitingServer && document.readFailure.isEmpty {
            document.readFailure = unreadable
        }
        markCopy(document, in: context)
        document.isProcessing = false
        try? context.save()
    }

    /// Starts again every reading cut short (the app closed or crashed while it said "Reading…"), for documents
    /// whose pages are on this iPhone. Safe to call often: at launch, on coming back, when a list shows.
    static func resumeUnfinished(in context: ModelContext) {
        let documents = (try? context.fetch(FetchDescriptor<MedicalDocument>(predicate: #Predicate { $0.isProcessing }))) ?? []
        for document in documents where !running.contains(document.syncID) && DocumentStore.hasPage(for: document.fileID, index: 0) {
            Task { await process(document) }
        }
    }

    /// Try again, from the document: the server's reading when it's still to come, otherwise a fresh reading.
    static func retry(_ document: MedicalDocument) async {
        document.readFailure = ""
        await process(document)
    }

    /// Fills in what the backend read (`Extracted` in server/app/schemas/documents.py). Values corrected by hand
    /// and a date set by hand stay as they are; a title and category from Care+ on this iPhone stay too.
    static func apply(_ read: JSON, to document: MedicalDocument, in context: ModelContext?) {
        let title = (read["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !document.isAISummary || document.title.isEmpty {
            if !title.isEmpty { document.title = title }
            document.categoryID = DocumentCategory.resolve(read["category"] as? String ?? "", kind: document.kind).rawValue
        }
        if !document.valuesEdited {
            let results = serverResults(read)
            let findings = serverFindings(read)
            let items = serverItems(read)
            if !results.isEmpty || !findings.isEmpty {
                document.results = results
                document.findings = findings
            }
            if !items.isEmpty { document.items = items }
        }
        if let raw = read["date"] as? String, let day = serverDay(raw) { document.setDate(day, from: .read) }
        if let issuer = read["issuer"] as? String, document.issuer.isEmpty { document.issuer = issuer }
        document.readingNote = (read["notes"] as? [String] ?? []).joined(separator: "\n")
        // Read by the model, from the text ("model") or from the pages' pictures ("vision").
        if !document.isAISummary { document.isAISummary = ["model", "vision"].contains(read["method"] as? String ?? "") }
        // The server saw the same file before: that document's id on this iPhone.
        if let earlier = read["duplicate_of"] as? String, document.duplicateOf.isEmpty, let context,
           let original = ((try? context.fetch(FetchDescriptor<MedicalDocument>())) ?? []).first(where: {
               $0.fileID.uuidString == earlier && $0.syncID != document.syncID
           }) {
            document.duplicateOf = original.syncID
        }
        document.awaitingServer = false
        document.readFailure = ""
    }

    static func serverResults(_ read: JSON) -> [LabValue] {
        (read["results"] as? [JSON] ?? []).compactMap { row in
            guard let test = row["test"] as? String, let value = (row["value"] as? NSNumber)?.doubleValue else { return nil }
            return LabValue(test: test, value: value, unit: row["unit"] as? String ?? "",
                            low: (row["low"] as? NSNumber)?.doubleValue, high: (row["high"] as? NSNumber)?.doubleValue)
        }
    }

    static func serverFindings(_ read: JSON) -> [LabFinding] {
        (read["findings"] as? [JSON] ?? []).compactMap { row in
            guard let test = row["test"] as? String, let result = row["result"] as? String else { return nil }
            return LabFinding(test: test, result: result, expected: row["expected"] as? String)
        }
    }

    static func serverItems(_ read: JSON) -> [PrescribedItem] {
        (read["items"] as? [JSON] ?? []).compactMap { row in
            guard let name = row["name"] as? String else { return nil }
            let fullName = [name, row["strength"] as? String].compactMap { $0 }.joined(separator: " ")
            let dose = [row["dose"], row["frequency"], row["instructions"]].compactMap { $0 as? String }.joined(separator: ", ")
            let unsure = row["unsure"] as? Bool ?? false
            return PrescribedItem(name: fullName, dose: dose, days: (row["duration_days"] as? NSNumber)?.intValue,
                                  unsure: unsure, unclear: unsure ? row["unclear"] as? String ?? "" : "")
        }
    }

    /// "2026-08-12" as that day.
    static func serverDay(_ raw: String, calendar: Calendar = .current) -> Date? {
        let parts = raw.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func hasValues(_ document: MedicalDocument) -> Bool {
        document.kind == .labReport ? !document.results.isEmpty || !document.findings.isEmpty : !document.items.isEmpty
    }

    /// Flags a document that repeats an earlier one, so it isn't counted twice.
    static func markCopy(_ document: MedicalDocument, in context: ModelContext) {
        guard document.duplicateOf.isEmpty else { return }
        let all = (try? context.fetch(FetchDescriptor<MedicalDocument>())) ?? []
        if let original = DocumentDuplicates.original(of: document, among: all) { document.duplicateOf = original.syncID }
    }

    private static func find(_ id: String, in context: ModelContext) -> MedicalDocument? {
        let document = try? context.fetch(FetchDescriptor<MedicalDocument>(predicate: #Predicate { $0.syncID == id })).first
        return document?.isDeleted == false ? document : nil
    }

    /// A rough title when there's no AI: the first line of a sensible length.
    private static func firstLine(of text: String) -> String? {
        text.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.count >= 4 && $0.count <= 40 }
    }
}

enum DocumentReader {
    struct Digest: Sendable {
        let title: String
        let category: DocumentCategory
        let summary: String
        let issuer: String
        let isMedical: Bool
    }

    /// Lab results or the medicine list read on this iPhone, already checked against the text.
    struct Values: Sendable {
        var results: [LabValue] = []
        var findings: [LabFinding] = []
        var items: [PrescribedItem] = []
    }

    /// The most text the on-device model is given at once (its context is small): a few pages of a report.
    static let deviceLimit = 6000

    /// Each page's text: the PDF's own (`layers`, exact) when the page came from a PDF that had it, otherwise
    /// on-device OCR of its picture.
    static func recognizeText(in pages: [Data], layers: [String?] = []) async -> [String] {
        var texts: [String] = []
        for (index, page) in pages.enumerated() {
            if index < layers.count, let layer = layers[index],
               layer.trimmingCharacters(in: .whitespacesAndNewlines).count >= DocumentStore.textLayerMinimum {
                texts.append(layer)
                continue
            }
            var request = RecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            guard let observations = try? await request.perform(on: page) else {
                texts.append("")
                continue
            }
            texts.append(observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n"))
        }
        return texts
    }

    /// A long report read on this iPhone a few pages at a time, the parts merged: each test once (the same test in
    /// another unit is its own result, as Neutrophils in % and as a count).
    static func values(inParts pages: [String], kind: DocumentKind) async -> Values? {
        var merged = Values()
        var read = false
        for part in DocumentText.parts(pages, limit: deviceLimit) {
            guard let values = await values(in: part, kind: kind) else { continue }
            read = true
            for result in values.results where !merged.results.contains(where: {
                $0.key == result.key && $0.unit.lowercased() == result.unit.lowercased()
            }) {
                merged.results.append(result)
            }
            for finding in values.findings where !merged.findings.contains(where: {
                ReadingCheck.normalized($0.test) == ReadingCheck.normalized(finding.test)
            }) {
                merged.findings.append(finding)
            }
            merged.items += values.items
        }
        return read ? merged : nil
    }

    /// Title, category, plain-language summary and who issued it, from Apple's on-device model.
    static func digest(of text: String, kind: DocumentKind) async -> Digest? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard !text.isEmpty, case .available = SystemLanguageModel.default.availability else { return nil }
            do {
                let session = LanguageModelSession(instructions: """
                    You read the text of a medical document the user scanned: a prescription or a lab report. \
                    Use only what the text says. Write a short title naming the main diagnosis or test, \
                    pick the closest category, and summarise the document in everyday words. \
                    For a prescription, list each medicine with how the document says to take it. \
                    For a lab report, say which results are marked high, low or normal. \
                    Do not add advice of your own; if something is unclear or unreadable, say so and suggest \
                    asking the doctor or pharmacist.
                    """)
                let categories = DocumentCategory.options(for: kind).map(\.title).joined(separator: ", ")
                let response = try await session.respond(
                    to: "Document type: \(kind.singular)\nCategories: \(categories)\n\nText:\n\(String(text.prefix(deviceLimit)))",
                    generating: DocumentDigestOutput.self
                )
                let output = response.content
                let issuer = output.issuer.trimmingCharacters(in: .whitespacesAndNewlines)
                return Digest(
                    title: output.title,
                    category: DocumentCategory.matching(output.category, kind: kind),
                    summary: output.summary,
                    // Only a name that's really on the page.
                    issuer: ReadingCheck.normalized(text).contains(ReadingCheck.normalized(issuer)) ? issuer : "",
                    isMedical: output.isMedicalDocument
                )
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }

    /// The values themselves from Apple's on-device model: each result's number and range, or each medicine.
    /// Whatever the text doesn't back up is dropped (`ReadingCheck`), so this is nil or checked values.
    static func values(in text: String, kind: DocumentKind) async -> Values? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard !text.isEmpty, case .available = SystemLanguageModel.default.availability else { return nil }
            let session = LanguageModelSession(instructions: """
                You copy values out of the text of a medical document. Copy only what is written, exactly: \
                never guess, round or convert a number. Leave out anything you can't read clearly.
                """)
            let page = String(text.prefix(deviceLimit))
            do {
                if kind == .labReport {
                    let output = try await session.respond(to: "Lab report text:\n\(page)", generating: LabValuesOutput.self).content
                    let rows = output.results.map { LabValue(test: $0.test, value: $0.value, unit: $0.unit, low: $0.low, high: $0.high) }
                    let words = output.findings.map {
                        LabFinding(test: $0.test, result: $0.result, expected: $0.expected.isEmpty ? nil : $0.expected)
                    }
                    return Values(results: ReadingCheck.results(rows, in: text), findings: ReadingCheck.findings(words, in: text))
                }
                let output = try await session.respond(to: "Prescription text:\n\(page)", generating: MedicineListOutput.self).content
                let rows = output.items.map { row in
                    PrescribedItem(name: [row.name, row.strength].filter { !$0.isEmpty }.joined(separator: " "),
                                   dose: row.howToTake, days: row.days.flatMap { $0 > 0 ? $0 : nil })
                }
                return Values(items: ReadingCheck.items(rows, in: text))
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct DocumentDigestOutput {
    @Guide(description: "Short title naming the main diagnosis or test, at most 6 words")
    var title: String
    @Guide(description: "Exactly one of the categories listed with the document, written the same way; Other if none fits")
    var category: String
    @Guide(description: "3 to 5 short plain-language sentences summarising the document")
    var summary: String
    @Guide(description: "The lab, hospital or doctor that issued it, exactly as written; empty if it isn't written")
    var issuer: String
    @Guide(description: "True only if the text is from a prescription or a medical lab report")
    var isMedicalDocument: Bool
}

@available(iOS 26.0, *)
@Generable
struct LabValuesOutput {
    @Guide(description: "Every test result written as a plain number in the text, one per test, in the order they appear")
    var results: [LabValueRow]
    @Guide(description: "Every test result written as a word or sign, not a number (Negative, Non reactive, Absent, Pale yellow)")
    var findings: [LabFindingRow]
}

@available(iOS 26.0, *)
@Generable
struct LabFindingRow {
    @Guide(description: "The test's name exactly as written")
    var test: String
    @Guide(description: "The result exactly as written")
    var result: String
    @Guide(description: "The expected or normal result as written beside it; empty if there's none")
    var expected: String
}

@available(iOS 26.0, *)
@Generable
struct LabValueRow {
    @Guide(description: "The test's name exactly as written")
    var test: String
    @Guide(description: "The result as a plain number exactly as written")
    var value: Double
    @Guide(description: "The unit exactly as written; empty if there's none")
    var unit: String
    @Guide(description: "The lower end of the reference range as written; nil if there's none")
    var low: Double?
    @Guide(description: "The upper end of the reference range as written; nil if there's none")
    var high: Double?
}

@available(iOS 26.0, *)
@Generable
struct MedicineListOutput {
    @Guide(description: "Every medicine or treatment prescribed in the text, in order")
    var items: [MedicineRow]
}

@available(iOS 26.0, *)
@Generable
struct MedicineRow {
    @Guide(description: "The medicine's name exactly as written, without its strength")
    var name: String
    @Guide(description: "The strength as written, like 500 mg; empty if there's none")
    var strength: String
    @Guide(description: "How to take it as written: dose, how often, before or after food")
    var howToTake: String
    @Guide(description: "For how many days, if written; nil if ongoing or not written")
    var days: Int?
}
#endif
