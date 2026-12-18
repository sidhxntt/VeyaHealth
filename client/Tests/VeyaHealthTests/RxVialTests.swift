import Foundation
import Testing
@testable import VeyaHealth

/// The medicine vial: which medicines it shows, the title's two lines, and the scramble.
@MainActor
struct RxVialTests {
    private func prescription(_ title: String, days: Int, _ items: [PrescribedItem]) -> MedicalDocument {
        let document = MedicalDocument(kind: .prescription, source: .scan, pageCount: 1, createdAt: Date.now.addingTimeInterval(Double(days) * 86_400))
        document.title = title
        document.isProcessing = false
        document.items = items
        return document
    }

    @Test func eachMedicineIsAPillarFromItsPrescription() {
        let rx = prescription("Dr. Rao · ENT", days: -2, [
            PrescribedItem(name: "Amoxicillin 500 mg", dose: "one capsule three times a day after food", days: 5),
            PrescribedItem(name: "Physiotherapy for back", dose: "", days: nil),
        ])
        let items = RxVial.items(in: [rx])
        #expect(items.count == 2)
        let amox = items.first { $0.course.medicine == "Amoxicillin" }
        #expect(amox?.lineA == "AMOXICILLIN")
        #expect(amox?.lineB == "500 MG")
        #expect(amox?.line.hasPrefix("One capsule three times a day after food. Until") == true)
        #expect(amox?.documentID == rx.syncID)
        let physio = items.first { $0.course.medicine.hasPrefix("Physiotherapy") }
        #expect(physio?.lineA == "PHYSIOTHERAPY")
        #expect(physio?.lineB == "FOR BACK")
        #expect(physio?.status == "No end date on the prescription")
    }

    @Test func someoneElsesPrescriptionIsLeftOut() {
        let theirs = prescription("Their doctor", days: -1, [PrescribedItem(name: "Metformin 500 mg", dose: "twice a day", days: 30)])
        theirs.isSomeoneElse = true
        #expect(RxVial.items(in: [theirs]).isEmpty)
    }

    @Test func theScrambleLandsOnTheWord() {
        #expect(RxVial.scramble("AMOXICILLIN", since: 0.6) == "AMOXICILLIN")
        let early = RxVial.scramble("AMOXICILLIN", since: 0.05)
        #expect(early.count == "AMOXICILLIN".count)
        #expect(early != "AMOXICILLIN")
        #expect(RxVial.scramble("500 MG", since: 0.1).contains(" "))
    }
}
