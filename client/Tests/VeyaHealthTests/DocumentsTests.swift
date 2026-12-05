import Foundation
import Testing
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
}
