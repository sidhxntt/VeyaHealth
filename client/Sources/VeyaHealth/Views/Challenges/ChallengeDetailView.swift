import SwiftData
import SwiftUI

// The running challenge's screens are ChallengeLoggerView and QuestMapView. This
// file keeps the sheet both use to log today.

/// Today's question, with a Protect offer after a slip when one is ready.
struct LogTodaySheet: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let challenge: PersonalChallenge
    /// Nil when the challenge carries on.
    let onDone: (ChallengeStatusView.Style?) -> Void

    @Environment(\.modelContext) private var context
    @State private var offeredProtect: ChallengeReward?
    /// A slip that would end the challenge is asked twice: the first tap only says what it does (18 Dec).
    @State private var confirmingSlip = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let reward = offeredProtect {
                Text("Use \(reward.name)?")
                    .font(Typography.cardTitle)
                Text("It restores today so your streak carries on. You can use it once.")
                    .font(Typography.subtext)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                HStack(spacing: 16) {
                    LottieArt(reward.art).frame(height: 90)
                    Spacer()
                }
                AsyncButton(label: "Use \(reward.name)", tone: (photoTheme?.cream ?? Theme.ink), stretches: true, instant: true, showsLine: false) {
                    challenge.use(reward, in: context)
                    finish()
                }
                Button("Not now") { finish() }
                    .font(Typography.button)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .frame(maxWidth: .infinity)
            } else {
                Text(challenge.todayQuestion)
                    .font(Typography.cardTitle)
                    .fixedSize(horizontal: false, vertical: true)
                AsyncButton(label: challenge.kind.winLabel, symbol: "checkmark", tone: ChallengeStyle.accent(challenge.gradientIndex), stretches: true, instant: true, showsLine: false) {
                    log(kept: true)
                }
                // On a photograph the pale pill had the photograph's light for its words too (white on white, 18 Dec):
                // it's the photograph's glass there, as on the Health Card.
                AsyncButton(label: confirmingSlip ? "Yes, log it and end" : challenge.kind.slipLabel, tone: photoTheme.map { $0.cream.opacity(0.12) } ?? Theme.solid, ink: (photoTheme?.cream ?? Theme.ink), stretches: true, instant: true, showsLine: false) {
                    if challenge.slipEndsIt, !confirmingSlip {
                        withAnimation(.snappy) { confirmingSlip = true }
                    } else {
                        log(kept: false)
                    }
                }
                Text(confirmingSlip
                    ? "A slip today ends this challenge: there's no day to spare and no power-up to restore it. You can start again any time."
                    : (challenge.slipEndsIt
                        ? "Be honest. A slip today ends this challenge, and you can start again any time."
                        : "Be honest: a slip is part of it, and power-ups can help."))
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
                if AlcoholSafety.isHeavy(kind: challenge.kind, drinksAWeek: challenge.baseline) {
                    Label(AlcoholSafety.warningSigns, systemImage: "cross.case.fill")
                        .font(Typography.caption)
                        .foregroundStyle(Theme.Metric.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(28)
        .frame(maxHeight: .infinity, alignment: .top)
        .adaptiveGround()
        .preferredColorScheme(photoTheme?.scheme ?? .light)
    }

    private func log(kept: Bool) {
        withAnimation(.snappy) { challenge.record(kept: kept, in: context) }
        if !kept, let protect = challenge.rescue {
            withAnimation(.snappy) { offeredProtect = protect }
            return
        }
        finish()
    }

    private func finish() {
        try? context.save()
        switch challenge.outcome {
        case .active:
            onDone(nil)
        case .passed:
            ChallengeReminders.cancel(challenge)
            onDone(.completed)
        case .failed:
            ChallengeReminders.cancel(challenge)
            onDone(.failed)
        }
    }
}

extension PersonalChallenge {
    /// Today's check-in question, worded for the challenge and its approach.
    var todayQuestion: String {
        let day = Day.distance(from: startDate, to: Day.today) + 1
        if kind == .quitSmoking, approach == .easeOff, day <= 7 {
            let half = max(1, Int((baseline / 2).rounded(.down)))
            return "Did you keep it to \(half) or fewer today?"
        }
        if kind == .digitalDetox, let cap = kind.target {
            return "Did you stay under \(cap.format(target)) today?"
        }
        if kind == .dailyMove, let goal = kind.target {
            return "Did you walk \(goal.format(target)) today?"
        }
        return kind.logQuestion
    }
}
