import Foundation
import SwiftData
import Vision
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Reads a document's text on the device, then has Care+ title, categorise and
/// summarise it. Without Apple Intelligence the text is still kept and shown.
/// Without it, the backend reads the uploaded pages instead (`SyncEngine.readOnServer`).
@MainActor
enum DocumentProcessor {
    static func process(_ document: MedicalDocument) async {
        let pages = DocumentStore.pageData(for: document.fileID, count: document.pageCount)
        let text = await DocumentReader.recognizeText(in: pages)
        let digest = await DocumentReader.digest(of: text, kind: document.kind)

        document.extractedText = text
        if let digest {
            document.title = digest.title
            document.summary = digest.summary
            document.categoryID = digest.category.rawValue
            document.isAISummary = true
        } else if let read = await SyncEngine.shared.readOnServer(document) {
            apply(read, to: document, text: text)
        } else {
            document.title = firstLine(of: text) ?? ""
        }
        document.isProcessing = false
        try? document.modelContext?.save()
    }

    /// What the backend read (`Extracted` in server/app/schemas/documents.py).
    private static func apply(_ read: JSON, to document: MedicalDocument, text: String) {
        let title = (read["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        document.title = title.isEmpty ? firstLine(of: text) ?? "" : title
        document.categoryID = DocumentCategory.resolve(read["category"] as? String ?? "", kind: document.kind).rawValue
        document.results = (read["results"] as? [JSON] ?? []).compactMap { row in
            guard let test = row["test"] as? String, let value = (row["value"] as? NSNumber)?.doubleValue else { return nil }
            return LabValue(test: test, value: value, unit: row["unit"] as? String ?? "",
                            low: (row["low"] as? NSNumber)?.doubleValue, high: (row["high"] as? NSNumber)?.doubleValue)
        }
        document.items = (read["items"] as? [JSON] ?? []).compactMap { row in
            guard let name = row["name"] as? String else { return nil }
            let fullName = [name, row["strength"] as? String].compactMap { $0 }.joined(separator: " ")
            let dose = [row["dose"], row["frequency"], row["instructions"]].compactMap { $0 as? String }.joined(separator: ", ")
            return PrescribedItem(name: fullName, dose: dose, days: (row["duration_days"] as? NSNumber)?.intValue)
        }
        document.isAISummary = (read["method"] as? String) == "model"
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
    }

    /// On-device OCR across every page.
    static func recognizeText(in pages: [Data]) async -> String {
        var parts: [String] = []
        for page in pages {
            var request = RecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            guard let observations = try? await request.perform(on: page) else { continue }
            let lines = observations.compactMap { $0.topCandidates(1).first?.string }
            if !lines.isEmpty { parts.append(lines.joined(separator: "\n")) }
        }
        return parts.joined(separator: "\n\n")
    }

    /// Title, category and plain-language summary from Apple's on-device model.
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
                    to: "Document type: \(kind.singular)\nCategories: \(categories)\n\nText:\n\(String(text.prefix(6000)))",
                    generating: DocumentDigestOutput.self
                )
                let output = response.content
                return Digest(
                    title: output.title,
                    category: DocumentCategory.matching(output.category, kind: kind),
                    summary: output.summary
                )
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
}
#endif
