import Foundation
import PDFKit
import Testing
import UIKit
@testable import VeyaHealth

/// Reading documents: the report's date, checking on-device values against the text, spotting copies, what counts
/// toward the person's own records, a correction typed by hand, and what the server sends back.
@MainActor
struct DocumentsTests {
    private let today = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 5))!

    private func day(_ text: String) -> [Int]? {
        ReportDate.find(in: text, today: today).map { [$0.year ?? 0, $0.month ?? 0, $0.day ?? 0] }
    }

    // MARK: Report date

    @Test func reportDates() {
        // India first (day/month); US-style only when month/day is the only reading that works.
        #expect(day("Date: 12/08/2026") == [2026, 8, 12])
        #expect(day("Date: 08/25/2026") == [2026, 8, 25])
        #expect(day("Reported 2026-03-04") == [2026, 3, 4])
        #expect(day("Collected on Aug 25, 2026") == [2026, 8, 25])
        #expect(day("Report date: 3rd March 2026") == [2026, 3, 3])
        // Dates of birth and follow-ups are skipped; the one named as the report's wins.
        #expect(day("DOB: 01/02/1980  Age 46\nPrinted 01/12/2026\nReported: 28/11/2026") == [2026, 11, 28])
        #expect(day("Age/Sex: 45 Y / M   Date: 12/08/2026") == [2026, 8, 12])
        #expect(day("Next visit 01/01/2027") == nil)
        // Nothing in the future, and no 31 April.
        #expect(day("Date: 12/08/2031") == nil)
        #expect(day("Date: 31/04/2026") == nil)
    }

    // MARK: On-device values

    @Test func onDeviceValuesMustBeOnThePage() {
        let text = "HbA1c 6.4 % 4.0 - 5.6\nLDL Cholesterol 134 mg/dL < 100\n"
        let read = [
            LabValue(test: "HbA1c", value: 6.4, unit: "%", low: 4.0, high: 5.6),
            // A slipped digit: not on the page.
            LabValue(test: "LDL Cholesterol", value: 143, unit: "mg/dL", low: nil, high: 100),
            // Made up.
            LabValue(test: "Vitamin D", value: 30, unit: "ng/mL", low: nil, high: nil),
            // A range limit that isn't on the line is dropped, the value kept.
            LabValue(test: "LDL Cholesterol", value: 134, unit: "mg/dL", low: 50, high: 100),
        ]
        let kept = ReadingCheck.results(read, in: text)
        #expect(kept.map(\.test) == ["HbA1c", "LDL Cholesterol"])
        #expect(kept[1].value == 134 && kept[1].low == nil && kept[1].high == 100)
        // "13" isn't inside "134".
        #expect(!ReadingCheck.contains(number: 13, in: "ldl 134 mg/dl"))
        #expect(ReadingCheck.contains(number: 6.4, in: "hba1c 6.40 %"))

        let items = ReadingCheck.items([PrescribedItem(name: "Metformin 500 mg", dose: "1-0-1", days: 30),
                                        PrescribedItem(name: "Aspirin 75 mg", dose: "", days: nil)],
                                       in: "1. Tab Metformin 500 mg 1-0-1 x 30 days")
        #expect(items.map(\.name) == ["Metformin 500 mg"])
    }

    // MARK: Copies

    @Test func copies() {
        let august = DateComponents(year: 2026, month: 8, day: 12)
        let report = DocumentDuplicates.Fingerprint(kind: .labReport, contentHash: "a", day: august, issuer: "city lab", values: ["hba1c=6.4"])
        // The same file.
        #expect(DocumentDuplicates.isCopy(.init(kind: .labReport, contentHash: "a", day: nil, issuer: "", values: []), of: report))
        // The same report scanned again: same date, lab and values.
        #expect(DocumentDuplicates.isCopy(.init(kind: .labReport, contentHash: "b", day: august, issuer: "city lab", values: ["hba1c=6.4"]), of: report))
        #expect(DocumentDuplicates.isCopy(.init(kind: .labReport, contentHash: "b", day: august, issuer: "", values: ["hba1c=6.4"]), of: report))
        // A different value, date or lab, or no values at all: not a copy.
        #expect(!DocumentDuplicates.isCopy(.init(kind: .labReport, contentHash: "b", day: august, issuer: "city lab", values: ["hba1c=6.1"]), of: report))
        #expect(!DocumentDuplicates.isCopy(.init(kind: .labReport, contentHash: "b", day: nil, issuer: "city lab", values: ["hba1c=6.4"]), of: report))
        #expect(!DocumentDuplicates.isCopy(.init(kind: .labReport, contentHash: "b", day: august, issuer: "other lab", values: ["hba1c=6.4"]), of: report))
        #expect(!DocumentDuplicates.isCopy(.init(kind: .prescription, contentHash: "a", day: august, issuer: "", values: []), of: report))
    }

    // MARK: What counts

    @Test func someoneElsesReportsAndCopiesDontCount() {
        let mine = MedicalDocument(kind: .labReport, source: .scan, pageCount: 1)
        mine.isProcessing = false
        let reading = MedicalDocument(kind: .labReport, source: .scan, pageCount: 1)
        let theirs = MedicalDocument(kind: .labReport, source: .scan, pageCount: 1)
        theirs.isProcessing = false
        theirs.isSomeoneElse = true
        let copy = MedicalDocument(kind: .labReport, source: .scan, pageCount: 1)
        copy.isProcessing = false
        copy.duplicateOf = mine.syncID
        #expect([mine, reading, theirs, copy].counted.map(\.syncID) == [mine.syncID])
        // The original deleted: the copy counts again. Said not to be a copy: it counts.
        #expect([copy].counted.count == 1)
        copy.countsAnyway = true
        #expect([mine, copy].counted.count == 2)
    }

    @Test func reportDateReplacesTheScanDateUnlessSetByHand() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        let document = MedicalDocument(kind: .labReport, source: .scan, pageCount: 1, createdAt: today)
        let read = calendar.date(from: DateComponents(year: 2025, month: 3, day: 4))!
        document.setDate(read, from: .read, calendar: calendar)
        #expect(document.addedAt == today && document.dateSource == .read)
        #expect(calendar.dateComponents([.year, .month, .day, .hour], from: document.createdAt) == DateComponents(year: 2025, month: 3, day: 4, hour: 12))
        let edited = calendar.date(from: DateComponents(year: 2025, month: 2, day: 1))!
        document.setDate(edited, from: .edited, calendar: calendar)
        // A later reading doesn't replace a date set by hand.
        document.setDate(read, from: .read, calendar: calendar)
        #expect(calendar.component(.month, from: document.createdAt) == 2)
    }

    @Test func syncFieldsRoundTrip() {
        let document = MedicalDocument(kind: .labReport, source: .scan, pageCount: 1)
        document.isSomeoneElse = true
        document.duplicateOf = "abc"
        document.readingNote = "Only the first 10 of 12 pages were read."
        document.valuesEdited = true
        let other = MedicalDocument(kind: .labReport, source: .scan, pageCount: 1)
        other.applySyncFields(document.syncFields)
        #expect(other.isSomeoneElse && other.duplicateOf == "abc" && other.valuesEdited)
        #expect(other.readingNote == document.readingNote)
        // A payload from an older app leaves them as they are.
        other.applySyncFields([:])
        #expect(other.isSomeoneElse)
    }

    // MARK: Corrections and the server's reading

    @Test func correctingAValue() {
        var draft = ResultDraft(LabValue(test: "HbA1c", value: 6.4, unit: "%", low: 4, high: 5.6), index: 0)
        #expect(draft.value == "6.4" && draft.low == "4")
        draft.value = "6,1"
        draft.high = ""
        #expect(draft.result == LabValue(test: "HbA1c", value: 6.1, unit: "%", low: 4, high: nil))
        draft.value = "six"
        #expect(draft.result == nil)
        var item = ItemDraft()
        item.name = " Metformin 500 mg "
        item.days = "0"
        #expect(item.item == PrescribedItem(name: "Metformin 500 mg", dose: "", days: nil))
    }

    @Test func serverReading() {
        let read: JSON = [
            "date": "2026-08-12",
            "results": [["test": "HbA1c", "value": 6.4, "unit": "%", "low": 4.0, "high": 5.6], ["test": "Broken"]],
            "items": [["name": "Metformin", "strength": "500mg", "frequency": "1-0-1", "duration_days": 30]],
        ]
        #expect(DocumentProcessor.serverResults(read) == [LabValue(test: "HbA1c", value: 6.4, unit: "%", low: 4, high: 5.6)])
        #expect(DocumentProcessor.serverItems(read) == [PrescribedItem(name: "Metformin 500mg", dose: "1-0-1", days: 30)])
        let calendar = Calendar(identifier: .gregorian)
        #expect(DocumentProcessor.serverDay("2026-08-12", calendar: calendar) == calendar.date(from: DateComponents(year: 2026, month: 8, day: 12)))
        #expect(DocumentProcessor.serverDay("12/08/2026") == nil)

        // A correction made by hand survives a reading that arrives later.
        let document = MedicalDocument(kind: .labReport, source: .scan, pageCount: 1)
        document.results = [LabValue(test: "HbA1c", value: 6.1, unit: "%", low: nil, high: nil)]
        document.valuesEdited = true
        document.awaitingServer = true
        DocumentProcessor.apply(read, to: document, in: nil)
        #expect(document.results.first?.value == 6.1 && !document.awaitingServer)
    }

    // MARK: Long reports

    @Test func longReportsKeepTheirResultsAndLoseTheirFurniture() {
        let header = "Patient NAME : Mr A Person\nSample Collected : Apr 08, 2025, 12:00 PM Report Date : Apr 08, 2025, 03:32 PM."
        let prose = "Lipid level assessments must be made following 9 to 12 hours of fasting, otherwise assay results might be off."
        let pages = ["\(header)\nHemoglobin 16.5 g/dL 13.0 - 17.0\nCalculated",
                     "\(header)\nMCV 85.9 fl 83 - 101\nCalculated\n\(prose)",
                     "\(header)\nUric Acid 5.5 mg/dL 3.4 - 7.0\nCalculated"]
        let cleaned = DocumentText.clean(pages)
        // The patient block (and its dated line, however long) once, on the first page; no prose.
        #expect(cleaned[0].hasPrefix("Patient NAME") && cleaned[0].contains("Report Date"))
        #expect(!cleaned[1].contains("Patient NAME") && !cleaned[2].contains("Patient NAME") && !cleaned[1].contains("assessments"))
        #expect(cleaned[1].contains("MCV 85.9") && cleaned[2].contains("Uric Acid 5.5"))
        // A result with a long reference range is a result, not prose.
        let row = "LDL Cholesterol 142 mg/dL Optimal: <100 Near Optimal: 100-129 Borderline High: 130-159 High: 160-189 Very High: >=190"
        #expect(DocumentText.clean([row])[0] == row)
        // A prescription keeps its sentences.
        #expect(DocumentText.clean([prose], prose: false)[0] == prose)
        // Parts break between pages, each page marked, empty ones skipped.
        let a = String(repeating: "a", count: 50), b = String(repeating: "b", count: 50)
        #expect(DocumentText.parts([a, "", b], limit: 70) == ["[Page 1]\n\(a)", "[Page 3]\n\(b)"])
        // "22/Feb/2026" is a date.
        #expect(day("Collected : 22/Feb/2026 07:09AM") == [2026, 2, 22])
    }

    @Test func resultsInWordsAndHardToReadMedicines() {
        let read: JSON = [
            "method": "vision",
            "findings": [["test": "HBsAg", "result": "Reactive", "expected": "Non reactive"], ["test": "Urine Glucose", "result": "Negative"]],
            "items": [["name": "Pan", "frequency": "morning and night (1-0-1)", "unsure": true, "unclear": "the strength"],
                      ["name": "Azithromycin", "strength": "500 mg", "unsure": false, "unclear": "ignored"]],
        ]
        let findings = DocumentProcessor.serverFindings(read)
        #expect(findings.map(\.test) == ["HBsAg", "Urine Glucose"] && findings[0].isUnexpected && !findings[1].isUnexpected)
        let items = DocumentProcessor.serverItems(read)
        #expect(items[0].unsure && items[0].unclear == "the strength" && !items[1].unsure && items[1].unclear.isEmpty)
        // A medicine saved before "unsure" existed reads as sure.
        let old = try? JSONDecoder().decode([PrescribedItem].self, from: Data(#"[{"name":"Metformin","dose":"1-0-1"}]"#.utf8))
        #expect(old?.first?.unsure == false && old?.first?.days == nil)
        // On the page, a result in words is kept; one that isn't there is dropped.
        let checked = ReadingCheck.findings([LabFinding(test: "Urine Glucose", result: "Negative", expected: "Negative"),
                                             LabFinding(test: "Nitrite", result: "Positive", expected: nil)],
                                            in: "Urine Glucose (sugar) Negative - Negative\nNitrite Negative - Negative")
        #expect(checked.map(\.test) == ["Urine Glucose"])
        // The list says when medicines need checking.
        let rx = MedicalDocument(kind: .prescription, source: .scan, pageCount: 1)
        rx.isProcessing = false
        rx.items = items
        #expect(rx.listStatus == "Check 1 medicine")
    }

    // MARK: A PDF with a password

    /// A one-page lab report PDF with a text layer, written with a user password the way labs email them.
    private func lockedReport(password: String) throws -> Data {
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let plain = UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            context.beginPage()
            ("Haemoglobin 13.5 g/dL, Fasting Glucose 92 mg/dL, Total Cholesterol 180 mg/dL" as NSString)
                .draw(at: CGPoint(x: 40, y: 60), withAttributes: [.font: UIFont.systemFont(ofSize: 12)])
        }
        let url = FileManager.default.temporaryDirectory.appending(path: "locked-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let written = try #require(PDFDocument(data: plain)).write(to: url, withOptions: [
            .userPasswordOption: password, .ownerPasswordOption: password + "-owner",
        ])
        #expect(written)
        return try Data(contentsOf: url)
    }

    @Test func pdfWithAPassword() async throws {
        let data = try lockedReport(password: "lab-1234")
        #expect(PDFDocument(data: data)?.isLocked == true)

        // No password, or the wrong one, doesn't open it.
        #expect(DocumentStore.openPDF(data) == nil)
        #expect(DocumentStore.openPDF(data, password: "lab-12345") == nil)

        // The right one opens it, and its pages draw and read from the unlocked document.
        let pdf = try #require(DocumentStore.openPDF(data, password: "lab-1234"))
        #expect(!pdf.isLocked && pdf.pageCount == 1)
        let page = try #require(DocumentStore.pdfPage(pdf, at: 0))
        #expect(page.picture.size.width > 1000 && page.picture.size.height > 1000)
        #expect(page.text?.contains("Haemoglobin 13.5 g/dL") == true)

        // Its bytes stay encrypted: read back, they're locked again. So nothing is drawn from them.
        let bytes = try #require(pdf.dataRepresentation())
        #expect(PDFDocument(data: bytes)?.isLocked == true)

        // Saved as any PDF is: a page picture and the page's own text, from the unlocked document.
        let id = UUID()
        defer { DocumentStore.delete(id) }
        let hash = try await DocumentStore.save(pdf: pdf, for: id)
        #expect(!hash.isEmpty && DocumentStore.hasPage(for: id, index: 0))
        #expect(DocumentStore.pageText(for: id, index: 0)?.contains("Fasting Glucose 92 mg/dL") == true)
    }
}
