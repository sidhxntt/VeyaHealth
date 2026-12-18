import Foundation
import Testing
@testable import VeyaHealth

/// The Health Profile's findings read against each other (Models/ProfileReconcile.swift). Each test is one of
/// the questions in docs/profile-questions.md, by its number there. The rules are tested on their own, with
/// records made here, so nothing depends on Daily Metrics or on the profile kept on the simulator.
@MainActor
@Suite(.serialized)
struct ProfileRulesTests {
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 12)) ?? .now

    private func ago(_ days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: -days, to: now) ?? now
    }

    private func report(_ results: [LabValue], daysAgo: Int, category: DocumentCategory = .other) -> MedicalDocument {
        let document = MedicalDocument(kind: .labReport, source: .scan, pageCount: 1, createdAt: ago(daysAgo))
        document.isProcessing = false
        document.categoryID = category.rawValue
        document.results = results
        return document
    }

    private func note(_ text: String, _ category: SymptomCategory, daysAgo: Int) -> SymptomNote {
        SymptomNote(text: text, styleID: 0, font: .handwritten, category: category, createdAt: ago(daysAgo))
    }

    private func finding(
        _ id: String,
        _ effect: CrossInsight.Effect,
        weight: Double = 0.5,
        sources: [HealthSource] = [.labs],
        entities: Set<String> = [],
        serious: Bool = false
    ) -> CrossInsight {
        CrossInsight(id: id, sources: sources, title: "Finding \(id)", detail: "", effect: effect, weight: weight,
                     entities: entities, usesSampleData: false, serious: serious)
    }

    private let ldlHigh = LabValue(test: "LDL Cholesterol", value: 148, unit: "mg/dL", low: nil, high: 100)
    private let ldlFine = LabValue(test: "LDL Cholesterol", value: 92, unit: "mg/dL", low: nil, high: 100)

    // MARK: Questions 1 and 2: a lab result against sleep

    @Test func tirednessPointsTheWayTheRecordsDo() {
        #expect(CrossProfile.tirednessReading(testOutOfRange: false, sleepShort: true) == .sleepNotTests)
        #expect(CrossProfile.tirednessReading(testOutOfRange: true, sleepShort: false) == .testNotSleep)
        #expect(CrossProfile.tirednessReading(testOutOfRange: true, sleepShort: true) == .either)
        #expect(CrossProfile.tirednessReading(testOutOfRange: false, sleepShort: false) == .neither)
    }

    @Test func shortSleepIsJudgedAgainstYourOwnUsual() {
        // Under the short-night line, whatever is usual.
        #expect(CrossProfile.sleepIsShort(recent: 6.2, usual: 6.3))
        // Seven hours is short for someone who usually sleeps eight.
        #expect(CrossProfile.sleepIsShort(recent: 7.0, usual: 8.0))
        #expect(!CrossProfile.sleepIsShort(recent: 7.4, usual: 7.6))
    }

    // MARK: Question 3: sleep as felt against sleep as measured

    @Test func aBadNightTheDeviceCalledFullIsNamed() {
        let notes = [
            (date: ago(2), text: "Barely slept, wide awake at 3"),
            (date: ago(5), text: "Couldn\u{2019}t sleep again"),
            (date: ago(8), text: "Headache after lunch"),
            (date: ago(11), text: "Slept badly"),
        ]
        // Every night reads eight hours, except the two around the last note.
        let short = Set([ago(11), ago(12)].map { Calendar.current.startOfDay(for: $0) })
        let nights = CrossProfile.mismatchedNights(notes) { short.contains($0) ? 5.0 : 8.0 }
        #expect(nights.count == 2)
        #expect(nights.allSatisfy { $0.hours >= 7 })
        // No reading for a night is not a full night.
        #expect(CrossProfile.mismatchedNights(notes) { _ in nil }.isEmpty)
    }

    // MARK: Question 11: prescribed against taken

    @Test func aResultIsReadWithTheDosesTaken() {
        #expect(CrossProfile.doseReading(taken: 20, due: 60, improved: false) == .missedAndNoBetter)
        #expect(CrossProfile.doseReading(taken: 20, due: 60, improved: true) == .missedButBetter)
        #expect(CrossProfile.doseReading(taken: 58, due: 60, improved: false) == .takenAndNoBetter)
        #expect(CrossProfile.doseReading(taken: 58, due: 60, improved: true) == .nothingToSay)
        // A handful of doses says nothing either way.
        #expect(CrossProfile.doseReading(taken: 1, due: 6, improved: false) == .nothingToSay)
    }

    @Test func untrackedIsNeverReadAsNotTaken() {
        let days = (1...30).map { DoseDay(day: Calendar.current.startOfDay(for: ago($0)), due: 1, taken: $0 % 2) }
        DoseCache.set([DoseRecord(name: "Atorvastatin 10 mg", days: days)])
        let statin = DoseCache.adherence(of: ["Atorvastatin"], from: ago(30), to: now)
        #expect(statin?.due == 30)
        #expect(statin?.taken == 15)
        #expect(DoseCache.adherence(of: ["Metformin"], from: ago(30), to: now) == nil)
        DoseCache.set([])
    }

    // MARK: Question 6: the silent finding

    @Test func anOutOfRangeResultNothingMentionsIsStillShown() {
        let labs = [report([ldlHigh], daysAgo: 20, category: .heart)]
        let quiet = CrossProfile.silentResults(labs: labs, covered: [], now: now)
        #expect(quiet.count == 1)
        #expect(quiet.first?.effect == .watch)
        #expect(quiet.first?.entities.contains("test:ldl") == true)
        // Another finding already speaks about it.
        let covered = [finding("lab-rx-1", .watch, entities: ["test:ldl"])]
        #expect(CrossProfile.silentResults(labs: labs, covered: covered, now: now).isEmpty)
        // A newer report with the test back in range retires the older one.
        let later = [report([ldlHigh], daysAgo: 90, category: .heart), report([ldlFine], daysAgo: 10, category: .heart)]
        #expect(CrossProfile.silentResults(labs: later, covered: [], now: now).isEmpty)
        // Older than six months isn't news.
        #expect(CrossProfile.silentResults(labs: [report([ldlHigh], daysAgo: 200)], covered: [], now: now).isEmpty)
    }

    // MARK: Question 5: symptoms with nothing behind them

    @Test func notesNothingExplainsAreSaidPlainly() {
        let notes = [2, 6, 11, 19].map { note("Headache", .head, daysAgo: $0) }
        let unexplained = CrossProfile.unexplainedNotes(notes, covered: [], now: now)
        #expect(unexplained.map(\.id) == ["unexplained-head"])
        // A finding that moves with them explains them.
        let explained = [finding("you-migraine", .watch, sources: [.symptoms], entities: ["cat:head"])]
        #expect(CrossProfile.unexplainedNotes(notes, covered: explained, now: now).isEmpty)
        // "Sleep looks unrelated" rules sleep out; it doesn't explain anything.
        let ruledOut = [finding("symptoms-sleep", .neutral, weight: 0, sources: [.symptoms, .metrics], entities: ["cat:head"])]
        #expect(CrossProfile.unexplainedNotes(notes, covered: ruledOut, now: now).count == 1)
        // Three notes isn't a pattern to remark on.
        #expect(CrossProfile.unexplainedNotes(Array(notes.prefix(3)), covered: [], now: now).isEmpty)
    }

    // MARK: Question 12: help and harm from one medicine

    @Test func oneMedicineTwoEffectsIsOneFinding() {
        let rx = MedicalDocument(kind: .prescription, source: .scan, pageCount: 1, createdAt: ago(30))
        rx.isProcessing = false
        rx.items = [PrescribedItem(name: "Amlodipine 5 mg", dose: "1-0-0", days: nil)]
        let tag = "doc:\(rx.fileID)"
        let eased = finding("rx-symptoms-a", .helping, sources: [.prescriptions, .symptoms], entities: [tag, "cat:chest"])
        let side = finding("rx-side-a", .watch, sources: [.prescriptions, .symptoms], entities: [tag, "cat:head"])
        let trades = CrossProfile.tradeOffs(prescriptions: [rx], in: [eased, side])
        #expect(trades.count == 1)
        #expect(trades.first?.title.contains("Amlodipine") == true)
        // It restates two findings that already count, so it adds nothing to the score.
        #expect(trades.first?.points == 0)
        #expect(CrossProfile.tradeOffs(prescriptions: [rx], in: [eased]).isEmpty)
    }

    // MARK: Question 7: small signals that add up

    @Test func findingsAboutTheSameAreaAreShownTogether() {
        let found = [
            finding("lab-silent-1", .watch, sources: [.labs], entities: ["test:ldl"]),
            finding("symptoms-heart", .watch, sources: [.symptoms, .metrics], entities: ["metric:heart"]),
            finding("unexplained-chest", .watch, weight: 0.3, sources: [.symptoms], entities: ["cat:chest"]),
        ]
        let groups = CrossProfile.grouped(found)
        #expect(groups.map(\.id) == ["group-chest"])
        #expect(groups.first?.points == 0)
        // Two findings, or three from one source, aren't a group.
        #expect(CrossProfile.grouped(Array(found.prefix(2))).isEmpty)
        let oneSource = (1...3).map { finding("lab-\($0)", .watch, sources: [.labs], entities: ["test:ldl"]) }
        #expect(CrossProfile.grouped(oneSource).isEmpty)
    }

    // MARK: Question 9: mood said two ways

    @Test func goodMoodTapsNextToAHighCheckInAreNamed() {
        let taps = (1...10).map { MindEntry(day: ago($0), kind: .mood, values: [4], tags: []) }
        let check = MindEntry(day: ago(4), kind: .phq9, values: [12], tags: [])
        let found = CrossProfile.moodTwoWays(MindSummary(entries: taps + [check]), now: now)
        #expect(found.map(\.id) == ["mind-two-ways"])
        // A low check-in agrees with the taps: nothing to say.
        let low = MindEntry(day: ago(4), kind: .phq9, values: [3], tags: [])
        #expect(CrossProfile.moodTwoWays(MindSummary(entries: taps + [low]), now: now).isEmpty)
    }

    // MARK: Question 48: one number hiding one problem

    @Test func goodThingsNeverCancelAFindingThatNeedsALook() {
        let helping = (1...5).map { finding("good-\($0)", .helping, weight: 0.6) }
        #expect(ScoreGuard.hold(for: helping) == nil)
        // Small things to watch don't hold the score.
        #expect(ScoreGuard.hold(for: helping + [finding("minor", .watch, weight: 0.3)]) == nil)
        // One worth acting on: never Excellent.
        #expect(ScoreGuard.hold(for: helping + [finding("lab-silent-1", .watch, weight: 0.5)])?.cap == ScoreGuard.watchCap)
        // A serious one: Fair at most.
        let allergy = finding("you-allergy-1", .watch, weight: 1, serious: true)
        #expect(ScoreGuard.hold(for: helping + [allergy])?.cap == ScoreGuard.seriousCap)
        #expect(ScoreGuard.seriousCap < 70 && ScoreGuard.watchCap < 85)
    }
}
