import SwiftData
import SwiftUI

// The running challenge's screens are ChallengeLoggerView and QuestMapView. This
// file keeps the sheet both use to log today.

/// Today's question, with a Protect offer after a slip when one is ready.
struct LogTodaySheet: View {
    let challenge: PersonalChallenge
    /// Nil when the challenge carries on.
    let onDone: (ChallengeStatusView.Style?) -> Void

    @Environment(\.modelContext) private var context
    @State private var offeredProtect: ChallengeReward?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let reward = offeredProtect {
                Text("Use \(reward.name)?")
                    .font(Typography.cardTitle)
                Text("It restores today so your streak carries on. You can use it once.")
                    .font(Typography.subtext)
                    .foregroundStyle(Theme.subtle)
                HStack(spacing: 16) {
                    LottieArt(reward.art).frame(height: 90)
                    Spacer()
                }
                AsyncButton(label: "Use \(reward.name)", tone: Theme.ink, stretches: true, instant: true, showsLine: false) {
                    challenge.use(reward, in: context)
                    finish()
                }
                Button("Not now") { finish() }
                    .font(Typography.button)
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity)
            } else {
                Text(challenge.todayQuestion)
                    .font(Typography.cardTitle)
                    .fixedSize(horizontal: false, vertical: true)
                AsyncButton(label: challenge.kind.winLabel, symbol: "checkmark", tone: ChallengeStyle.accent(challenge.gradientIndex), stretches: true, instant: true, showsLine: false) {
                    log(kept: true)
                }
                AsyncButton(label: challenge.kind.slipLabel, tone: Theme.solid, ink: Theme.ink, stretches: true, instant: true, showsLine: false) {
                    log(kept: false)
                }
                Text("Be honest: a slip is part of it, and power-ups can help.")
                    .font(Typography.caption)
                    .foregroundStyle(Theme.subtle)
            }
        }
        .padding(28)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.background)
        .preferredColorScheme(.light)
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
        let calendar = Calendar.current
        let day = (calendar.dateComponents([.day], from: startDate, to: calendar.startOfDay(for: .now)).day ?? 0) + 1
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
