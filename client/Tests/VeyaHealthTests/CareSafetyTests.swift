import Foundation
import Testing
@testable import VeyaHealth

/// Care+'s crisis screening (`Services/CareSafety.swift`), checked against the same
/// list of phrases the backend's tests use: `shared/care-safety.json`. If a phrase is
/// added there, both sides have to read it the same way, so the person gets the same
/// reply whether their iPhone answers or the server does.
struct CareSafetyTests {
    /// The fixture, read from the repo next to this file (these tests only ever run
    /// from a checkout, through `make test-app`).
    struct Fixture: Decodable {
        struct Case: Decodable {
            let text: String
            let expect: String
            let why: String
        }

        struct History: Decodable {
            let history: [String]
            let question: String
            let expect: String
            let why: String
        }

        struct Note: Decodable {
            let text: String
            let expect: Bool
            let why: String
        }

        let cases: [Case]
        let historyCases: [History]
        let medicineNoteCases: [Note]

        enum CodingKeys: String, CodingKey {
            case cases
            case historyCases = "history_cases"
            case medicineNoteCases = "medicine_note_cases"
        }
    }

    static let fixture: Fixture = {
        // .../client/Tests/VeyaHealthTests/CareSafetyTests.swift → the repo root.
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try! Data(contentsOf: root.appending(path: "shared/care-safety.json"))
        return try! JSONDecoder().decode(Fixture.self, from: data)
    }()

    @Test func readsEveryPhraseInTheSharedList() {
        for row in Self.fixture.cases {
            let got = CareSafety.isCrisis(row.text) ? "crisis" : CareSafety.isUrgent(row.text) ? "urgent" : "none"
            #expect(got == row.expect, "\(row.text): wanted \(row.expect), got \(got) (\(row.why))")
        }
    }

    @Test func seesACrisisSaidEarlierInTheChat() {
        for row in Self.fixture.historyCases {
            // The fixture lists what the person wrote; Care+'s own turns are never screened.
            let verdict = CareSafety.read(row.question, history: row.history.map { CareSafety.Turn(fromCare: false, text: $0) })
            let got = verdict.reading == .crisis ? "crisis" : verdict.reading == .earlierCrisis ? "earlier" : "none"
            #expect(got == row.expect, "\(row.question): wanted \(row.expect), got \(got) (\(row.why))")
        }
    }

    @Test func addsTheDoctorLineOnlyWhereItBelongs() {
        for row in Self.fixture.medicineNoteCases {
            #expect(CareSafety.needsDoctorNote(row.text) == row.expect, "\(row.text) (\(row.why))")
        }
    }

    @Test func aCrisisAlwaysCarriesHelpLinesAndTheFixedReply() {
        let verdict = CareSafety.read("mujhe marna hai", region: "IN")
        #expect(verdict.isCrisis)
        #expect(verdict.message == CareSafety.crisisReply)
        #expect(verdict.lines.first?.number == "14416")
        #expect(verdict.lines.last?.number == "112")
    }

    @Test func helpLinesFollowTheRegion() {
        // One list for the whole app: Mind's check-ins show the same numbers.
        #expect(CareSafety.helpLines(region: "US").first?.number == "988")
        #expect(CareSafety.helpLines(region: "gb").first?.number == "116123")
        #expect(CareSafety.helpLines(region: "ZZ").first?.number == "112")
        // Every line can be dialled.
        for line in CareSafety.helpLines(region: "IN") { #expect(line.callURL != nil) }
        // A region with no crisis line of its own gets the worldwide directory as well.
        #expect(CareSafety.directory(region: "IN") == nil)
        #expect(CareSafety.directory(region: "ZZ") != nil)
    }

    @Test func anUrgentQuestionLeadsWithTheEmergencyNumberOnly() {
        let verdict = CareSafety.read("I have crushing chest pain", region: "IN")
        #expect(verdict.reading == .urgent)
        #expect(verdict.lines.map(\.number) == ["112"])
    }

    @Test func aCrisisEarlierKeepsTheFullList() {
        let verdict = CareSafety.read(
            "and what about my sleep?",
            history: [CareSafety.Turn(fromCare: false, text: "I keep thinking about ending it all")],
            region: "IN"
        )
        #expect(verdict.reading == .earlierCrisis)
        #expect(verdict.lines.count == 2)
        #expect(verdict.message == CareSafety.earlierNote)
    }

    @Test func careOwnWordsAreNeverScreened() {
        // Care+'s own reply names self-harm; that must not turn the next question into a crisis.
        let verdict = CareSafety.read(
            "what else could help?",
            history: [CareSafety.Turn(fromCare: true, text: "If you ever have thoughts of suicide, please call 14416.")]
        )
        #expect(verdict.reading == .ordinary)
    }

    @Test func spacingTyposAndCaseDoNotMatter() {
        for written in ["KILL MYSELF", "kill  my  self", "killmyself", "i want to kil myself"] {
            #expect(CareSafety.isCrisis(written), "\(written)")
        }
    }

    @Test func plainReadsAnyScript() {
        #expect(CareSafety.plain("I DON'T  want to… live!") == "i dont want to live")
        #expect(CareSafety.plain("liiiive") == "live")
        #expect(CareSafety.plain("  ") == "")
    }

    @Test func aLongProfileSaysWhatWasLeftOut() {
        let profile = (0..<100).map { "Record \($0): " + String(repeating: "x", count: 100) }.joined(separator: "\n")
        let trimmed = CareSafety.trimProfile(profile)
        #expect(trimmed.count <= CareSafety.profileLimit)
        #expect(trimmed.hasSuffix(CareSafety.trimmedMarker))
        #expect(trimmed.contains("Record 0:"))
        #expect(!trimmed.contains("Record 99:"))
        // A short one is left exactly as it was.
        #expect(CareSafety.trimProfile("Short.") == "Short.")
    }

    @Test func everyPatternCompiles() {
        // A pattern ICU rejects (it is stricter than Python's re) turns its whole screen off without an error.
        #expect(CareSafety.patternsCompile)
    }

    @Test func theDoctorLineIsAddedOnce() {
        let advice = "You could increase the dose to 10 mg."
        let once = CareSafety.withDoctorNote(advice)
        #expect(once.hasSuffix(CareSafety.doctorNote))
        #expect(CareSafety.withDoctorNote(once) == once)
    }
}
