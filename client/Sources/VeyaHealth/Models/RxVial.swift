import Foundation

/// The medicine vial (DESIGN.md › Documents › The medicine vial): the medicines in the person's own prescriptions,
/// one at a time, as Rūna's pillars. Only what the prescriptions say: the medicine and its strength, the
/// instructions, how long it's for, and which prescription it's from.
@MainActor
enum RxVial {
    struct Item: Identifiable, Hashable {
        let course: RecordTrends.Course
        /// The `syncID` of the prescription it's from, when it's still here.
        let documentID: String?

        var id: String { course.id }

        /// The pill's word: the medicine's first word.
        var tab: String { String(course.medicine.split(separator: " ").first ?? Substring(course.medicine)) }

        /// The title's two lines: the medicine, then its strength ("AMOXICILLIN" / "500 MG"). With no strength,
        /// a name of several words is split after its first ("PHYSIOTHERAPY" / "FOR BACK").
        var lineA: String { lines.a.uppercased() }
        var lineB: String { lines.b.uppercased() }
        private var lines: (a: String, b: String) {
            if !course.strength.isEmpty { return (course.medicine, course.strength) }
            let words = course.medicine.split(separator: " ")
            guard words.count > 1 else { return (course.medicine, "") }
            return (String(words[0]), words.dropFirst().joined(separator: " "))
        }

        /// "Until 11 Dec", "Finished 3 Nov", or that the prescription gives no end.
        var status: String {
            guard let end = course.end else { return "No end date on the prescription" }
            let day = end.formatted(.dateTime.day().month(.abbreviated))
            return course.isOngoing ? "Until \(day)" : "Finished \(day)"
        }

        /// The sentence beside the count: the instructions, how long, and the prescription it's from.
        var line: String {
            var parts: [String] = []
            let dose = course.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
            if !dose.isEmpty { parts.append(dose.prefix(1).uppercased() + dose.dropFirst()) }
            parts.append(status)
            parts.append("From \(course.document), \(course.start.formatted(.dateTime.day().month(.abbreviated)))")
            return parts.map { $0.hasSuffix(".") ? String($0.dropLast()) : $0 }.joined(separator: ". ") + "."
        }

        /// The vial's back: what turns past on every change.
        var back: [String] {
            [course.strength.isEmpty ? course.category.title : course.strength,
             course.isOngoing ? "Taking now" : "Finished",
             course.start.formatted(.dateTime.day().month(.abbreviated).year())]
        }
    }

    /// Every medicine in the counted prescriptions, taking now first, then the latest; at most twelve.
    static func items(in documents: [MedicalDocument]) -> [Item] {
        let prescriptions = documents.counted.filter { $0.kind == .prescription }
        let summary = RecordTrends.prescriptions(in: documents)
        return summary.courses.prefix(12).map { course in
            let source = prescriptions.first { $0.createdAt == course.start && $0.displayTitle == course.document }
            return Item(course: course, documentID: source?.syncID)
        }
    }

    /// How many prescriptions have medicines in them.
    static func prescriptionCount(in documents: [MedicalDocument]) -> Int {
        documents.counted.filter { $0.kind == .prescription && !$0.items.isEmpty }.count
    }

    /// Care+ about one medicine, from the prescription's own words.
    static func topic(_ item: Item) -> CareTopic {
        let course = item.course
        let dose = course.instructions.isEmpty ? "" : " Instructions: \(course.instructions)."
        return CareTopic(
            id: "medicine-course:\(course.id)",
            source: .prescriptions,
            title: course.name,
            summary: "\(course.name), on the prescription \(course.document) of \(course.start.formatted(.dateTime.day().month(.abbreviated).year())).\(dose) \(item.status).",
            take: "This is \(course.medicine) as your prescription lists it. Take it as written, and ask your doctor or pharmacist before changing or stopping it.",
            questions: ["What is this medicine for?", "What side effects should I watch for?", "Can I take it with my other medicines?", "What if I miss a dose?"]
        )
    }

    // MARK: The title's scramble

    nonisolated private static let glyphs = Array("ABCDEFGHKMNRSTUVXYZ0123456789#/")

    /// Rūna's scramble at `since` seconds after a change: each letter runs through glyphs, changing every 42 ms,
    /// and letter i lands at 18% + 72% × i/(n−1) of 560 ms, so the word resolves left to right.
    nonisolated static func scramble(_ text: String, since: TimeInterval) -> String {
        guard since >= 0, since < 0.56, !text.isEmpty else { return text }
        let k = since / 0.56
        let letters = Array(text)
        let n = Double(max(1, letters.count - 1))
        let tick = UInt64(since / 0.042)
        return String(letters.enumerated().map { i, letter in
            if letter == " " || k >= 0.18 + 0.72 * Double(i) / n { return letter }
            var h = UInt64(i + 1) &* 0x9E37_79B9_7F4A_7C15 ^ (tick &+ 7) &* 0xBF58_476D_1CE4_E5B9
            h ^= h >> 31
            return glyphs[Int(h % UInt64(glyphs.count))]
        })
    }
}
