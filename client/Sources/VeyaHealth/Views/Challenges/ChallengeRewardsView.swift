import Inject
import SwiftData
import SwiftUI

/// Rewards for one challenge, on two pages: badges unlock with the best streak;
/// power-ups unlock the same way and can each be used once.
struct ChallengeRewardsView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let challenge: PersonalChallenge

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var page = 0
    @State private var confirming: ChallengeReward?
    @State private var used: ChallengeReward?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ChallengeHeader(onBack: { dismiss() })

            Text("Rewards")
                .font(Typography.heading)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, ScreenLayout.margin)
            Text("Best streak: \(challenge.bestStreak) day\(challenge.bestStreak == 1 ? "" : "s")")
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.top, 4)

            TabView(selection: $page) {
                ForEach(Array(ChallengeReward.pages.enumerated()), id: \.offset) { index, rewards in
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            ForEach(rewards) { reward in
                                RewardTile(
                                    reward: reward,
                                    unlocked: challenge.isUnlocked(reward),
                                    used: challenge.isUsed(reward),
                                    blocker: challenge.blocker(for: reward),
                                    onUse: { confirming = reward }
                                )
                            }
                        }
                        .padding(.horizontal, ScreenLayout.margin)
                        .padding(.vertical, 20)
                    }
                    .scrollIndicators(.hidden)
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            HStack(spacing: 6) {
                ForEach(ChallengeReward.pages.indices, id: \.self) { index in
                    Circle()
                        .fill(index == page ? (photoTheme?.cream ?? Theme.ink) : Theme.Metric.track)
                        .frame(width: 6, height: 6)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 16)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Page \(page + 1) of \(ChallengeReward.pages.count)")
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .skyBackground(.challenges)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme == nil ? .light : .dark)
        .alert(
            confirming.map { "Use \($0.name)?" } ?? "",
            isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
            presenting: confirming
        ) { reward in
            Button("Use") {
                withAnimation(.snappy) { challenge.use(reward, in: context) }
                try? context.save()
                used = reward
            }
            Button("Cancel", role: .cancel) {}
        } message: { reward in
            Text("\(reward.detail). Each power-up can be used once per challenge.")
        }
        .sensoryFeedback(.success, trigger: used)
        .enableInjection()
    }
}

private struct RewardTile: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let reward: ChallengeReward
    let unlocked: Bool
    let used: Bool
    let blocker: String?
    let onUse: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            LottieArt(reward.art, animates: unlocked && !used)
                .frame(height: 76)
                .saturation(unlocked ? 1 : 0)
                .opacity(unlocked ? 1 : 0.45)
                .overlay(alignment: .topTrailing) {
                    if !unlocked {
                        Image(systemName: "lock.fill")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                }
            Text(reward.name)
                .font(Typography.subtext)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text(unlocked || reward.isPowerUp ? reward.detail : "Unlock at \(reward.unlockDays) day streak")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            footer
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 210)
        .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Theme.surface), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var footer: some View {
        if !reward.isPowerUp {
            Text(unlocked ? "Unlocked" : "Locked")
                .font(Typography.caption)
                .foregroundStyle(unlocked ? (photoTheme?.cream ?? Theme.ink) : (photoTheme?.soft ?? Theme.subtle))
        } else if let blocker {
            Text(blocker == "Unlock at \(reward.unlockDays) day streak" ? "Unlock at \(reward.unlockDays) days" : blocker)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .multilineTextAlignment(.center)
        } else {
            AsyncButton(label: "Use", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false, compact: true) {
                onUse()
            }
        }
    }
}
