import Foundation
import Testing
@testable import VeyaHealth

/// The lab tube: which results stand on it, in what order, and where the beam rests when left alone.
@MainActor
struct LabReadTests {
    private func report(_ title: String, _ category: DocumentCategory, days: Int, _ results: [LabValue]) -> MedicalDocument {
        let document = MedicalDocument(kind: .labReport, source: .scan, pageCount: 1, createdAt: Date(timeIntervalSince1970: 1_750_000_000 + Double(days) * 86_400))
        document.title = title
        document.categoryID = category.rawValue
        document.isProcessing = false
        document.results = results
        return document
    }

    @Test func eachTestStandsOnceAtItsLatestResult() {
        let march = report("Lipid profile", .heart, days: 0, [LabValue(test: "LDL cholesterol", value: 130, unit: "mg/dL", low: nil, high: 100)])
        let june = report("Lipid profile", .heart, days: 90, [
            LabValue(test: "LDL cholesterol", value: 118, unit: "mg/dL", low: nil, high: 100),
            LabValue(test: "HDL cholesterol", value: 48, unit: "mg/dL", low: 40, high: nil),
        ])
        let markers = LabRead.markers(in: [june, march])
        #expect(markers.count == 2)
        let ldl = markers.first { $0.id == "ldl" }
        #expect(ldl?.value == 118)
        #expect(ldl?.status == "High")
        #expect(ldl?.note.hasPrefix("Was 130") == true)
        #expect(ldl?.documentID == june.syncID)
        #expect(markers.first { $0.id == "hdl" }?.note == "First result")
    }

    @Test func someoneElsesReportIsLeftOff() {
        let theirs = report("Thyroid", .thyroid, days: 0, [LabValue(test: "TSH", value: 2, unit: "mIU/L", low: 0.4, high: 4)])
        theirs.isSomeoneElse = true
        #expect(LabRead.markers(in: [theirs]).isEmpty)
    }

    @Test func theBeamRestsOnResultsOutsideTheirRangeFirst() {
        let r = report("Panel", .other, days: 0, [
            LabValue(test: "A", value: 5, unit: "", low: 1, high: 10),
            LabValue(test: "B", value: 50, unit: "", low: 1, high: 10),
            LabValue(test: "C", value: 5, unit: "", low: 1, high: 10),
            LabValue(test: "D", value: 0.5, unit: "", low: 1, high: 10),
        ])
        let markers = LabRead.markers(in: [r])
        let tour = LabRead.tour(markers)
        #expect(tour.count >= 2)
        #expect(Set(tour.prefix(2).map { markers[$0].test }) == ["B", "D"])
    }

    @Test func noRangeIsSaidPlainly() {
        let r = report("Panel", .other, days: 0, [LabValue(test: "Ferritin", value: 62, unit: "ng/mL", low: nil, high: nil)])
        let marker = LabRead.markers(in: [r]).first
        #expect(marker?.status == "No range")
        #expect(marker?.rangeLine == "No range on the report")
        #expect(LabRead.number(5.4) == 5.4.formatted(.number.precision(.fractionLength(0...2))))
    }
}
