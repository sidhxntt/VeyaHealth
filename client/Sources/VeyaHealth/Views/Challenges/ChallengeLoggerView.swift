import Inject
import SwiftData
import SwiftUI

/// A running challenge (Daylight): the challenge's gradient as a hero with the
/// streak in big numerals and the pogo character, this week's flames on glass,
/// hold-to-log, the stats and the next reward. The map button opens the quest
/// map, the trophy the rewards. See DESIGN.md › Personal Challenges.
struct ChallengeLoggerView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let challenge: PersonalChallenge
    var onMap: () -> Void = {}
    var onRewards: () -> Void = {}
    /// Called when the challenge ends here, with the screen to show.
    var onEnded: (ChallengeStatusView.Style) -> Void = { _ in }

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var holdProgress: Double = 0
    @State private var confetti = 0
    @State private var logging = false
    @State private var appeared = false

    private static let holdDuration = 1.1

    var body: some View {
        let accent = ChallengeStyle.accent(challenge.gradientIndex)

        GeometryReader { outer in
            ScrollView {
                VStack(spacing: 0) {
                    hero
                        .padding(.top, outer.safeAreaInsets.top)
                        .background {
                            GeometryReader { geo in
                                UnevenRoundedRectangle(bottomLeadingRadius: 40, bottomTrailingRadius: 40, style: .continuous)
                                    .fill(LinearGradient(colors: ChallengeStyle.colors(challenge.gradientIndex), startPoint: UnitPoint(x: 0.33, y: 0), endPoint: UnitPoint(x: 0.67, y: 1)))
                                    .overlay(alignment: .leading) {
                                        Circle()
                                            .fill(RadialGradient(colors: [Color(hex: 0xFFE6BE, opacity: 0.35), .clear], center: .center, startRadius: 0, endRadius: 150))
                                            .frame(width: 300, height: 300)
                                            .offset(x: -80, y: 30)
                                    }
                                    .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 40, bottomTrailingRadius: 40, style: .continuous))
                                    .frame(height: geo.size.height + 72)
                            }
                        }

                    WeekFlames(challenge: challenge, accent: accent)
                        .padding(.vertical, 18)
                        .padding(.horizontal, 14)
                        .adaptiveGlass(radius: 28)
                        .padding(.horizontal, 24)
                        .padding(.top, 4)

                    action(accent: accent)
                        .padding(.horizontal, 24)
                        .padding(.top, 26)
                        .reveal(appeared, delay: 0.1)

                    stats
                        .padding(.horizontal, 24)
                        .padding(.top, 22)
                        .reveal(appeared, delay: 0.16)

                    if let reward = nextReward {
                        rewardCard(reward)
                            .padding(.horizontal, 24)
                            .padding(.top, 12)
                            .reveal(appeared, delay: 0.22)
                    }

                    if !challenge.reasons.isEmpty {
                        Text("Doing this for: \(challenge.reasons.joined(separator: ", "))")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                            .padding(.top, 16)
                    }
                }
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: .top)
        }
        .adaptiveGround()
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .sheet(isPresented: $logging) {
            LogTodaySheet(challenge: challenge) { ended in
                logging = false
                if let ended { onEnded(ended) }
            }
            .presentationDetents([.medium])
            .photoSheet(photoTheme)
            .presentationCornerRadius(32)
        }
        .sensoryFeedback(.success, trigger: confetti)
        .onAppear { appeared = true }
        .enableInjection()
    }

    // MARK: Hero

    private var hero: some View {
        VStack(spacing: 6) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "arrow.left")
                        .frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Back")
                Spacer()
                Eyebrow(dayLine, color: .white)
                Spacer()
                HStack(spacing: 4) {
                    Button(action: onMap) {
                        Image(systemName: "map")
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Quest map")
                    Button(action: onRewards) {
                        Image(systemName: "trophy")
                            .frame(width: 44, height: 44, alignment: .trailing)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Rewards")
                }
            }
            .foregroundStyle(photoTheme?.cream ?? Color.primary)
            .font(Typography.button)
            .buttonStyle(.plain)

            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 18) {
                    Text(heroTitle)
                        .font(Typography.title)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(challenge.title)
                        .accessibilityAddTraits(.isHeader)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        CountUpText(value: challenge.streak, size: 72)
                            .contentTransition(.numericText())
                        Text("day\nstreak")
                            .font(Typography.subtext)
                            .opacity(0.9)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(challenge.streak) day streak")
                }
                Spacer(minLength: 0)
                LottieArt("Pogo")
                    .frame(width: 118, height: 250)
                    .bobbing()
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .padding(.top, 6)
    }

    /// The challenge's name, on one line like every heading.
    private var heroTitle: String { challenge.title }

    private var dayLine: String {
        "Day \(max(1, challenge.elapsedDays)) of \(challenge.goalDays)"
    }

    // MARK: Action

    /// Hold to log; or today's result; or, when the challenge has ended on a
    /// slip, the Protect that can save it.
    @ViewBuilder private func action(accent: Color) -> some View {
        let today = challenge.log(on: Day.today)
        VStack(spacing: 10) {
            if challenge.outcome == .failed {
                rescueCard
            } else if let today {
                Button { logging = true } label: {
                    Label(
                        today.kept ? "Logged · \(challenge.kind.winLabel.lowercased()) today" : "Slip logged today",
                        systemImage: today.kept ? "checkmark.circle.fill" : "arrow.uturn.backward.circle"
                    )
                    .font(Typography.button)
                    .foregroundStyle(today.kept ? Color.white : (photoTheme?.cream ?? Theme.ink))
                    .frame(maxWidth: .infinity)
                    .frame(height: 72)
                    .background(today.kept ? Theme.good : (photoTheme.map { $0.cream.opacity(0.1) } ?? Theme.solid), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
                .buttonStyle(CardButtonStyle())
                .accessibilityHint("Change today's log")
                Text(today.kept ? "Streak \(challenge.streak). See you tomorrow." : "Tomorrow's a fresh day. Tap to change today's log.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            } else {
                holdButton(accent: accent)
                Button { logging = true } label: {
                    Text("Slipped today? Tap here to log it honestly.")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .underline()
                }
                .buttonStyle(.plain)
            }
        }
        .overlay(alignment: .top) {
            ConfettiBurst(trigger: confetti)
                .offset(y: 36)
        }
    }

    private func holdButton(accent: Color) -> some View {
        let colors = ChallengeStyle.colors(challenge.gradientIndex)
        return ZStack(alignment: .leading) {
            LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
            GeometryReader { geo in
                Rectangle()
                    .fill(.white.opacity(0.22))
                    .frame(width: geo.size.width * holdProgress)
            }
            Text(holdProgress > 0 ? "Keep holding…" : holdLabel)
                .font(Typography.button)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
        }
        .frame(height: 72)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .compositingGroup()
        .shadow(color: accent.opacity(0.45), radius: 14, y: 12)
        .scaleEffect(holdProgress > 0 ? 0.98 : 1)
        .animation(.spring(duration: 0.25), value: holdProgress > 0)
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onLongPressGesture(minimumDuration: Self.holdDuration) {
            logKept()
        } onPressingChanged: { pressing in
            if pressing {
                withAnimation(.linear(duration: Self.holdDuration)) { holdProgress = 1 }
            } else if challenge.log(on: Day.today) == nil {
                withAnimation(.easeOut(duration: 0.2)) { holdProgress = 0 }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(holdLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { logKept() }
    }

    private var holdLabel: String {
        switch challenge.kind {
        case .quitSmoking: "Hold to log a smoke-free day"
        case .quitAlcohol: "Hold to log an alcohol-free day"
        case .digitalDetox: "Hold to log a day under your cap"
        case .dailyMove: "Hold to log your step goal"
        case .custom: "Hold to log today"
        }
    }

    private func logKept() {
        withAnimation(.snappy) { challenge.record(kept: true, in: context) }
        try? context.save()
        holdProgress = 0
        confetti += 1
        if challenge.outcome == .passed {
            ChallengeReminders.cancel(challenge)
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                onEnded(.completed)
            }
        }
    }

    /// Shown when a slip has ended the challenge but a Protect can restore it.
    @ViewBuilder private var rescueCard: some View {
        if let rescue = challenge.rescue {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    LottieArt(rescue.art).frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Use \(rescue.name)?")
                            .font(Typography.subtext)
                        Text("It restores the missed day so your streak carries on.")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                }
                HStack(spacing: 10) {
                    AsyncButton(label: "Use it", tone: (photoTheme?.cream ?? Theme.ink), stretches: true, instant: true, showsLine: false, compact: true) {
                        withAnimation(.snappy) { challenge.use(rescue, in: context) }
                        try? context.save()
                        confetti += 1
                    }
                    AsyncButton(label: "See result", tone: photoTheme.map { $0.cream.opacity(0.12) } ?? Theme.solid, ink: (photoTheme?.cream ?? Theme.ink), stretches: true, instant: true, showsLine: false, compact: true) {
                        endAsFailed()
                    }
                }
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(18)
            .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .compositingGroup()
            .shadow(color: (photoTheme?.deep ?? Theme.ink).opacity(0.08), radius: 14, y: 10)
        } else {
            AsyncButton(label: "See result", symbol: "arrow.right", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false) {
                endAsFailed()
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func endAsFailed() {
        ChallengeReminders.cancel(challenge)
        onEnded(.failed)
    }

    // MARK: Stats

    private var stats: some View {
        HStack(spacing: 10) {
            // "Achieved 100%" on day 1 read as the challenge being done (18 Dec): it's the share of days kept so far.
            statTile("Kept so far", "\(Int((challenge.achieved * 100).rounded()))%")
            statTile("Completed", "\(challenge.daysCompleted)/\(challenge.effectiveGoal)")
            statTile("Best", "\(challenge.bestStreak)")
        }
    }

    private func statTile(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            Text(value)
                .font(Typography.numeral(28))
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .compositingGroup()
        .shadow(color: (photoTheme?.deep ?? Theme.ink).opacity(0.07), radius: 12, y: 10)
        .accessibilityElement(children: .combine)
    }

    // MARK: Next reward

    /// The locked reward closest to unlocking.
    private var nextReward: ChallengeReward? {
        ChallengeReward.all
            .filter { !challenge.isUnlocked($0) }
            .min { $0.unlockDays < $1.unlockDays }
    }

    private func rewardCard(_ reward: ChallengeReward) -> some View {
        let left = max(reward.unlockDays - challenge.streak, 0)
        let progress = min(Double(challenge.streak) / Double(reward.unlockDays), 1)
        return Button(action: onRewards) {
            HStack(spacing: 14) {
                LottieArt(reward.art).frame(width: 56, height: 48)
                VStack(alignment: .leading, spacing: 8) {
                    Text(reward.name)
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    GeometryReader { geo in
                        Capsule().fill(photoTheme.map { $0.cream.opacity(0.14) } ?? Theme.solid)
                            .overlay(alignment: .leading) {
                                Capsule()
                                    .fill(LinearGradient(colors: ChallengeStyle.colors(challenge.gradientIndex), startPoint: .leading, endPoint: .trailing))
                                    .frame(width: max(8, geo.size.width * progress))
                            }
                    }
                    .frame(height: 8)
                    Text("\(left) more day\(left == 1 ? "" : "s") of streak to unlock")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .compositingGroup()
            .shadow(color: (photoTheme?.deep ?? Theme.ink).opacity(0.07), radius: 12, y: 10)
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityElement(children: .combine)
    }
}
