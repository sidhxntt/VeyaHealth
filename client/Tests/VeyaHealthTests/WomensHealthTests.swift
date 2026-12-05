import Foundation
import Testing
@testable import VeyaHealth

/// Women's Health's cycle outlook (hormonal contraception, PCOS, perimenopause), the
/// pregnancy date checks, and the water, alcohol and help-line safety rules.
@MainActor
struct WomensHealthTests {
    /// Two five-day periods four weeks apart, read mid-cycle (around ovulation).
    private func summary() -> CycleSummary {
        var days: [CycleDay] = []
        for start in [Day.key(year: 2026, month: 10, day: 1), Day.key(year: 2026, month: 10, day: 29)] {
            for offset in 0..<5 { days.append(CycleDay(day: Day.adding(offset, to: start), flow: .medium, symptoms: [])) }
        }
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 12)) ?? .now
        return CycleSummary.build(days, now: now)
    }

    // MARK: Outlook

    @Test func hormonalContraceptionComesFirst() {
        #expect(CycleOutlook.of(contraception: .pill, pcos: true, stage: .perimenopause) == .hormonal(.pill))
        #expect(CycleOutlook.of(contraception: .implant, pcos: false, stage: .periods) == .hormonal(.implant))
        #expect(CycleOutlook.of(contraception: .injection, pcos: false, stage: .trying) == .hormonal(.injection))
    }

    @Test func pcosThenPerimenopauseThenIUD() {
        #expect(CycleOutlook.of(contraception: .condoms, pcos: true, stage: .periods) == .pcos)
        #expect(CycleOutlook.of(contraception: nil, pcos: false, stage: .perimenopause) == .perimenopause)
        #expect(CycleOutlook.of(contraception: .iud, pcos: false, stage: .periods) == .maybeHormonal)
        #expect(CycleOutlook.of(contraception: .nothing, pcos: false, stage: .periods) == .standard)
        #expect(CycleOutlook.of(contraception: nil, pcos: false, stage: nil) == .standard)
    }

    @Test func onlyNaturalCyclesShowAFertileWindow() {
        #expect(CycleOutlook.standard.showsFertileWindow)
        #expect(CycleOutlook.maybeHormonal.showsFertileWindow)
        #expect(!CycleOutlook.hormonal(.pill).showsFertileWindow)
        #expect(!CycleOutlook.pcos.showsFertileWindow)
        #expect(!CycleOutlook.perimenopause.showsFertileWindow)
        #expect(!CycleOutlook.standard.approximate)
        #expect(CycleOutlook.pcos.approximate && CycleOutlook.maybeHormonal.approximate)
        #expect(CycleOutlook.standard.note == nil)
        #expect(CycleOutlook.hormonal(.pill).bleedWord == "Bleed")
    }

    @Test func standardSummaryKeepsTheWindow() {
        let cycle = summary().softened(.standard)
        #expect(cycle.fertile != nil)
        #expect(cycle.ovulation != nil)
        // Mid-cycle (day 12 or 13, depending on how days are stamped): a phase past the period.
        #expect(cycle.phase != nil && cycle.phase != .menstrual)
    }

    @Test func softenedSummaryDropsTheWindowAndGuessedPhases() {
        let plain = summary()
        for outlook in [CycleOutlook.hormonal(.pill), .pcos, .perimenopause] {
            let cycle = plain.softened(outlook)
            #expect(cycle.fertile == nil)
            #expect(cycle.ovulation == nil)
            #expect(cycle.phase == nil)
            // The expected date and the counts stay, marked approximate by the outlook.
            #expect(cycle.nextStart == plain.nextStart)
            #expect(cycle.cycleDay == plain.cycleDay)
            #expect(cycle.outlook == outlook)
        }
    }

    @Test func softenedSummaryKeepsThePeriodPhase() {
        var days: [CycleDay] = []
        let start = Day.key(year: 2026, month: 11, day: 8)
        for offset in 0..<5 { days.append(CycleDay(day: Day.adding(offset, to: start), flow: .medium, symptoms: [])) }
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 12)) ?? .now
        let cycle = CycleSummary.build(days, now: now).softened(.pcos)
        #expect(cycle.phase == .menstrual)
    }

    @Test func careTextSaysWhy() {
        #expect(summary().softened(.pcos).careText.contains("PCOS"))
        #expect(!summary().softened(.standard).careText.contains("PCOS"))
    }

    // MARK: Pregnancy

    @Test func pastDueOnlyOnceProgressStops() {
        let now = Date.now
        let due = { (days: Int) in Calendar.current.date(byAdding: .day, value: days, to: now) ?? now }
        #expect(!PregnancyGuide.isPastDue(due: due(30), now: now))
        #expect(!PregnancyGuide.isPastDue(due: due(-7), now: now))
        #expect(PregnancyGuide.isPastDue(due: due(-30), now: now))
        // A due date too far ahead isn't "past due" either.
        #expect(!PregnancyGuide.isPastDue(due: due(400), now: now))
    }

    // MARK: Water

    @Test func waterEntriesAreCapped() {
        #expect(WaterLog.clamped(250) == 250)
        #expect(WaterLog.clamped(10_000) == WaterLog.maxEntry)
        #expect(WaterLog.clamped(-50) == 0)
    }

    @Test func waterCautionPastFiveLitres() {
        #expect(!WaterLog.isPastCaution(total: 2400))
        #expect(!WaterLog.isPastCaution(total: 5000))
        #expect(WaterLog.isPastCaution(total: 5250))
    }

    // MARK: Quit alcohol

    @Test func heavyDrinkersGetTheWithdrawalAdvice() {
        #expect(!AlcoholSafety.isHeavy(kind: .quitAlcohol, drinksAWeek: 8))
        #expect(AlcoholSafety.isHeavy(kind: .quitAlcohol, drinksAWeek: 15))
        #expect(!AlcoholSafety.isHeavy(kind: .quitSmoking, drinksAWeek: 40))
        var draft = ChallengeDraft(kind: .quitAlcohol)
        draft.baseline = 20
        #expect(draft.needsDoctorAdvice)
    }

    // MARK: Help lines

    @Test func helpLinesByRegion() {
        #expect(MindHelp.lines(for: "IN").contains { $0.number == "14416" })
        #expect(!MindHelp.lines(for: "DE").contains { $0.number == "14416" })
        #expect(!MindHelp.lines(for: nil).contains { $0.number == "14416" })
        #expect(MindHelp.hasLocalLine(for: "IN"))
        #expect(MindHelp.hasLocalLine(for: "US"))
        #expect(!MindHelp.hasLocalLine(for: "DE"))
        #expect(!MindHelp.hasLocalLine(for: nil))
    }
}
