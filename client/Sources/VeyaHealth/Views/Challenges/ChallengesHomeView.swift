import Charts
import Inject
import SwiftData
import SwiftUI

/// Personal Challenges: a summary, then subtabs Active · Passed · Failed. Active
/// shows its challenges as a stack (`PeekDeck`, as on Lab Reports: streak, progress,
/// the last 7 days, today's log) and the days-kept chart for the one on top; Passed
/// and Failed list the finished ones.
struct ChallengesHomeView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    var onChoose: () -> Void = {}
    var onOpen: (PersonalChallenge) -> Void = { _ in }
    var onOpenPast: (PersonalChallenge) -> Void = { _ in }

    private enum Tab: Hashable { case active, passed, failed }

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \PersonalChallenge.createdAt, order: .reverse) private var challenges: [PersonalChallenge]
    @State private var tab: Tab = .active
    /// The challenge on top of the Active stack; the chart follows it.
    @State private var frontID: PersistentIdentifier?

    /// Running challenges, plus ended ones whose result hasn't been shown yet.
    private var active: [PersonalChallenge] {
        challenges.filter { $0.outcome == .active || !$0.resultSeen }
    }

    private var past: [PersonalChallenge] {
        challenges.filter { $0.outcome != .active && $0.resultSeen }
    }

    var body: some View {
        VStack(spacing: 0) {
            ChallengeHeader(onBack: { dismiss() }) {
                HStack(spacing: 8) {
                    Button(action: onChoose) {
                        Image(systemName: "plus")
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("New challenge")
                    ScoreAvatar()
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow(eyebrowLine, color: (photoTheme?.tone ?? Sky.challenges.eyebrow))
                        .padding(.bottom, 6)
                    Text("Personal Challenges")
                        .font(Typography.heading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .accessibilityAddTraits(.isHeader)

                    if challenges.isEmpty {
                        intro
                    } else {
                        summary
                            .padding(.top, 18)

                        SubTabs(selection: $tab, tabs: [
                            SubTab(value: .active, title: "Active", count: active.count),
                            SubTab(value: .passed, title: "Passed", count: passed.count),
                            SubTab(value: .failed, title: "Failed", count: failed.count),
                        ])
                        .padding(.top, 22)

                        Group {
                            switch tab {
                            case .active: activeSection
                            case .passed: pastSection(passed, passed: true)
                            case .failed: pastSection(failed, passed: false)
                            }
                        }
                        .id(tab)
                        .transition(.opacity)
                    }
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 32)
                .animation(.snappy, value: tab)
            }
            .scrollIndicators(.hidden)
        }
        .skyBackground(.challenges)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .enableInjection()
    }

    private var passed: [PersonalChallenge] { past.filter { $0.outcome == .passed } }
    private var failed: [PersonalChallenge] { past.filter { $0.outcome != .passed } }

    /// Best streak, days kept and running count across challenges.
    private var summary: some View {
        let best = challenges.map(\.bestStreak).max() ?? 0
        let kept = challenges.reduce(0) { $0 + $1.keptDays }
        return HStack(spacing: 0) {
            stat("\(best)", label: "Best streak", symbol: "flame.fill", color: Theme.Metric.orange)
            Rectangle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.08)).frame(width: 1, height: 40)
            stat("\(kept)", label: "Days kept", symbol: "checkmark.circle.fill", color: Theme.good)
            Rectangle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.08)).frame(width: 1, height: 40)
            stat("\(passed.count)", label: "Passed", symbol: "trophy.fill", color: (photoTheme?.tone ?? Sky.challenges.eyebrow))
        }
        .padding(.vertical, 16)
        .adaptiveGlass(radius: 24)
    }

    private func stat(_ value: String, label: String, symbol: String, color: Color) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(Typography.caption)
                    .foregroundStyle(color)
                Text(value)
                    .font(Typography.numeral(28))
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            }
            Text(label)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var eyebrowLine: String {
        if challenges.isEmpty { return "Private to you" }
        // "Running" is only what's still going, as Today at a glance counts it. A challenge that has ended waits in
        // Active until its result is seen: it's named as ended, never counted as running.
        let running = challenges.filter { $0.outcome == .active }.count
        let ended = active.count - running
        let passed = past.filter { $0.outcome == .passed }.count
        return "\(running) running" + (ended > 0 ? " · \(ended) ended" : "") + " · \(passed) passed"
    }

    // MARK: Intro

    private var intro: some View {
        EmptyStateView(
            art: "Pogo",
            artHeight: 190,
            tint: (photoTheme?.tone ?? Sky.challenges.eyebrow),
            eyebrow: "No challenges yet",
            title: "Pick a challenge, log it every day and unlock rewards",
            message: "Quit smoking, cut screen time, move more, or set your own.",
            benefits: [
                EmptyStateBenefit(symbol: "flame.fill", title: "Build a streak", detail: "Hold to log each day you keep it"),
                EmptyStateBenefit(symbol: "map.fill", title: "Follow the quest map", detail: "Chests along the path hold power-ups"),
                EmptyStateBenefit(symbol: "trophy.fill", title: "Unlock rewards", detail: "Badges, Protects, Tonics and Bombs"),
            ],
            actionTitle: "Choose a Challenge",
            action: onChoose,
            footnote: "Challenges are private to you.",
            margin: 0,
            scrolls: false
        )
        .padding(.top, 8)
    }

    // MARK: Active

    @ViewBuilder private var activeSection: some View {
        if active.isEmpty {
            InlineEmptyState(
                symbol: "flame",
                title: "No challenge running",
                message: "Start one and build a streak, a day at a time.",
                tint: (photoTheme?.tone ?? Sky.challenges.eyebrow),
                actionTitle: "Choose a Challenge",
                action: onChoose
            )
            .padding(.top, 24)
        } else {
            // All of them as a stack (as on Lab Reports): swipe sideways for the next, tap to open.
            PeekDeck(
                items: active,
                onOpen: onOpen,
                label: { "\($0.title). \(activeLine($0))" },
                tint: { ChallengeStyle.accent($0.gradientIndex) },
                onFront: { challenge in withAnimation(.snappy) { frontID = challenge.persistentModelID } }
            ) { challenge, _, _ in
                ActiveChallengeCard(challenge: challenge, line: activeLine(challenge))
                    .contextMenu { deleteButton(challenge) }
            }
            .padding(.top, 16)

            // Only the challenge on top of the stack, in its colour; it changes as the stack is swiped.
            if let front = active.first(where: { $0.persistentModelID == frontID }) ?? active.first {
                ChartCard(title: "Days kept since the start", trailing: front.title) {
                    DaysKeptChart(challenges: [front])
                        .frame(height: 150)
                        .id(front.persistentModelID)
                        .transition(.opacity)
                }
                .padding(.top, 16)
            }
        }
    }

    private func activeLine(_ challenge: PersonalChallenge) -> String {
        switch challenge.outcome {
        case .passed: "Completed. Tap to see your result"
        case .failed: "Ended. Tap to see your result"
        case .active: "Day \(challenge.elapsedDays) of \(challenge.goalDays) · \(challenge.daysCompleted)/\(challenge.effectiveGoal) kept"
        }
    }

    // MARK: Past

    @ViewBuilder
    private func pastSection(_ shown: [PersonalChallenge], passed: Bool) -> some View {
        if shown.isEmpty {
            InlineEmptyState(
                symbol: passed ? "trophy" : "hand.thumbsup",
                title: passed ? "No passes yet" : "Nothing failed",
                message: passed ? "Finish a challenge and it shows up here." : "Keep it that way!",
                tint: (photoTheme?.tone ?? Sky.challenges.eyebrow)
            )
            .padding(.top, 20)
        } else {
            VStack(spacing: 10) {
                ForEach(shown) { challenge in
                    Button { onOpenPast(challenge) } label: {
                        PastChallengeCard(challenge: challenge)
                    }
                    .buttonStyle(CardButtonStyle())
                    .contextMenu { deleteButton(challenge) }
                }
            }
            .padding(.top, 16)
        }
    }

    private func deleteButton(_ challenge: PersonalChallenge) -> some View {
        Button(role: .destructive) {
            ChallengeReminders.cancel(challenge)
            withAnimation { context.delete(challenge) }
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }
}

/// A running challenge on its gradient: the art, the title and day, the streak
/// in big numbers, a bar of days kept against the goal, the last 7 days as dots
/// (filled when kept, crossed when slipped, faint when not logged or not started)
/// and whether today is logged.
private struct ActiveChallengeCard: View {
    @Environment(\.photoTheme) private var photoTheme
    let challenge: PersonalChallenge
    let line: String

    var body: some View {
        let calendar = Day.calendar
        let today = calendar.startOfDay(for: Day.now)
        let days = (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        let progress = min(1, Double(challenge.daysCompleted) / Double(challenge.effectiveGoal))
        let todayKey = Day.key(of: today, calendar: calendar)
        let loggedToday = challenge.log(on: todayKey) != nil

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(challenge.title)
                        .font(Typography.cardTitle)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(line)
                        .font(Typography.caption)
                        .opacity(0.9)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                LottieArt(challenge.kind.art)
                    .frame(width: 96, height: 96)
                    .accessibilityHidden(true)
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "flame.fill")
                    .font(Typography.subtext)
                Text("\(challenge.streak)")
                    .font(Typography.numeral(40))
                Text("day streak")
                    .font(Typography.subtext)
                    .opacity(0.9)
            }
            .padding(.top, 2)

            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { geo in
                    Capsule().fill(.white.opacity(0.25))
                        .overlay(alignment: .leading) {
                            Capsule().fill(.white)
                                .frame(width: max(8, geo.size.width * progress))
                        }
                }
                .frame(height: 8)
                Text("\(challenge.daysCompleted) of \(challenge.effectiveGoal) days kept")
                    .font(Typography.caption)
                    .opacity(0.9)
            }
            .padding(.top, 12)

            HStack(spacing: 0) {
                ForEach(days, id: \.self) { day in
                    VStack(spacing: 5) {
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(Typography.caption)
                            .opacity(calendar.isDate(day, inSameDayAs: today) ? 1 : 0.75)
                        dot(for: day, today: today)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 16)
            .accessibilityHidden(true)

            HStack(spacing: 6) {
                Image(systemName: loggedToday ? "checkmark.circle.fill" : "hand.tap.fill")
                Text(loggedToday ? (challenge.kept(on: todayKey) ? "\(challenge.kind.winLabel) today" : "Slip logged today") : "Log today")
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
            }
            .font(Typography.caption)
            .padding(.horizontal, 14)
            .frame(height: 40)
            .background(loggedToday ? Color.white.opacity(0.2) : (photoTheme?.cream ?? Color.white.opacity(0.95)), in: Capsule())
            .foregroundStyle(loggedToday ? Color.white : (photoTheme?.deep ?? ChallengeStyle.accent(challenge.gradientIndex)))
            .padding(.top, 16)
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ChallengeStyle.gradient(challenge.gradientIndex), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(.white.opacity(0.18), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(challenge.title). \(line). \(challenge.streak) day streak, \(challenge.daysCompleted) of \(challenge.effectiveGoal) days kept. \(loggedToday ? "Logged today" : "Not logged today")")
    }

    @ViewBuilder
    private func dot(for day: Date, today: Date) -> some View {
        let key = Day.key(of: day)
        let started = key >= challenge.startDate
        if let log = challenge.log(on: key) {
            Image(systemName: log.kept ? "checkmark" : "xmark")
                .font(Typography.caption)
                .fontWeight(.bold)
                .foregroundStyle(log.kept ? ChallengeStyle.accent(challenge.gradientIndex) : .white)
                .frame(width: 26, height: 26)
                .background(log.kept ? Color.white : Color.white.opacity(0.2), in: Circle())
        } else {
            Circle()
                .strokeBorder(.white.opacity(started ? 0.6 : 0.2), style: StrokeStyle(lineWidth: 1.5, dash: Day.calendar.isDate(day, inSameDayAs: today) ? [3, 3] : []))
                .frame(width: 26, height: 26)
        }
    }
}

/// A finished challenge, full width: a passed or failed seal on its colour, the
/// title and dates, how many days were kept, a bar of kept against the goal, and
/// the best streak.
private struct PastChallengeCard: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let challenge: PersonalChallenge

    var body: some View {
        let passed = challenge.outcome == .passed
        let share = min(1, Double(challenge.daysCompleted) / Double(challenge.effectiveGoal))
        let accent = ChallengeStyle.accent(challenge.gradientIndex)

        HStack(alignment: .top, spacing: 14) {
            Image(systemName: passed ? "checkmark.seal.fill" : "xmark.seal.fill")
                .font(Typography.cardTitle)
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(ChallengeStyle.gradient(challenge.gradientIndex), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(challenge.title)
                        .font(Typography.button)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    Text(passed ? "Passed" : "Ended")
                        .font(Typography.caption)
                        .foregroundStyle(passed ? Theme.good : Theme.Metric.orange)
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background((passed ? Theme.good : Theme.Metric.orange).opacity(0.12), in: Capsule())
                        .fixedSize()
                }
                Text("\(challenge.startDate.challengeDay) – \(challenge.finishedDate.challengeDay)")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                GeometryReader { geo in
                    Capsule().fill(accent.opacity(0.15))
                        .overlay(alignment: .leading) {
                            Capsule().fill(accent)
                                .frame(width: max(6, geo.size.width * share))
                        }
                }
                .frame(height: 6)
                .padding(.top, 4)
                HStack {
                    Text("\(challenge.daysCompleted) of \(challenge.effectiveGoal) days kept")
                    Spacer(minLength: 6)
                    Label("Best \(challenge.bestStreak)", systemImage: "flame.fill")
                }
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 24, shadow: false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(challenge.title), \(passed ? "passed" : "ended"), \(challenge.daysCompleted) of \(challenge.effectiveGoal) days kept, best streak \(challenge.bestStreak)")
    }
}

/// Cumulative kept days for each running challenge, one line each in its colour.
private struct DaysKeptChart: View {
    let challenges: [PersonalChallenge]

    private struct Point: Identifiable {
        let id: String
        let challenge: String
        let day: Int
        let kept: Int
    }

    private var points: [Point] {
        challenges.flatMap { challenge -> [Point] in
            var total = 0
            return (0..<max(1, challenge.elapsedDays)).compactMap { offset in
                if challenge.kept(on: Day.adding(offset, to: challenge.startDate)) { total += 1 }
                return Point(id: "\(challenge.reminderID)-\(offset)", challenge: challenge.title, day: offset + 1, kept: total)
            }
        }
    }

    var body: some View {
        Chart(points) { point in
            LineMark(x: .value("Day", point.day), y: .value("Kept", point.kept))
                .foregroundStyle(by: .value("Challenge", point.challenge))
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
        }
        .chartForegroundStyleScale(
            domain: challenges.map(\.title),
            range: challenges.map { ChallengeStyle.accent($0.gradientIndex) }
        )
        .chartLegend(position: .bottom, alignment: .leading)
        // One challenge needs no key: the card's title names it.
        .chartLegend(challenges.count > 1 ? .visible : .hidden)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisValueLabel {
                    if let day = value.as(Int.self) {
                        Text("Day \(day)").font(Typography.caption)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Theme.Metric.track.opacity(0.5))
                AxisValueLabel {
                    if let kept = value.as(Int.self) {
                        Text("\(kept)").font(Typography.caption)
                    }
                }
            }
        }
    }
}
