import Inject
import SwiftData
import SwiftUI

/// The quest (Construct Design · dash, fitted to a challenge): the whole challenge as a little clay model
/// floating on a sky in the challenge's colour, the trail running from the podium (day 1) to the flag (the
/// last day), the part you've covered drawn as one line of progress, and you riding it while the streak
/// rolls above. Drag the model and it tilts with real depth. Log today from the glass bar: your answer
/// flies to the rider, becomes its tag, and the rider moves on along the trail.
/// See DESIGN.md › Personal Challenges › Quest.
struct QuestMapView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let challenge: PersonalChallenge
    /// Called when a log here ends the challenge, with the screen to show.
    var onEnded: (ChallengeStatusView.Style) -> Void = { _ in }

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motion = QuestMotion()
    @State private var confetti = 0
    @State private var hops = 0
    /// The answer, for a moment the rider's tag.
    @State private var flag: String?
    /// A log on its way from the bar to the rider.
    @State private var note: Note?
    @State private var chipFrames: [Int: CGRect] = [:]
    @State private var stageFrame: CGRect = .zero

    private struct Note: Equatable {
        let id: Int
        let text: String
        let from: CGPoint
        let to: CGPoint
        var go: Bool
    }

    static let cream = Color(hex: 0xFBF6EE)
    private var accent: Color { ChallengeStyle.accent(challenge.gradientIndex) }
    private var goal: Int { max(challenge.goalDays, 1) }
    private var ink2: Color { (photoTheme?.cream ?? Theme.ink).opacity(0.62) }

    var body: some View {
        GeometryReader { geo in
            // The model is the screen's width (and a little over), as tall as the room allows.
            let side = max(240, min(geo.size.width + 12, geo.size.height - 330))
            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 24)
                    .padding(.top, 4)
                Spacer(minLength: 0)
                QuestStage(motion: motion, scene: scene, size: side, hops: hops)
                    .frame(width: side, height: side)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("quest")) } action: { stageFrame = $0 }
                    .accessibilityLabel("Your quest as a model: a trail from day 1 to the flag on day \(goal). You're on day \(min(todayIndex, goal)).")
                Spacer(minLength: 0)
                bar
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .coordinateSpace(.named("quest"))
        .overlay { flyingNote }
        .background { if photoTheme == nil { sky.ignoresSafeArea() } }
        // On a photograph, the photograph seen from inside (no pastel sky under cream words).
        .adaptiveGround(.clear)
        .overlay { ConfettiBurst(trigger: confetti) }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .sensoryFeedback(.success, trigger: confetti)
        .onAppear { motion.start(ride: riderAt, reduced: reduceMotion) }
        .onDisappear { motion.stop() }
        .screenEntrance(.rise)
        .enableInjection()
    }

    /// The sky, in the challenge's own colour: deeper at the top, almost white at the bottom.
    private var sky: some View {
        LinearGradient(stops: [
            .init(color: accent.mix(with: .white, by: 0.45), location: 0),
            .init(color: accent.mix(with: .white, by: 0.62), location: 0.38),
            .init(color: accent.mix(with: .white, by: 0.8), location: 0.74),
            .init(color: accent.mix(with: .white, by: 0.92), location: 1),
        ], startPoint: .top, endPoint: .bottom)
    }

    // MARK: Header

    private var header: some View {
        let passed = challenge.outcome == .passed
        let streak = challenge.streak
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Button { dismiss() } label: {
                    Image(systemName: "arrow.left")
                        .font(Typography.button)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .frame(width: 36, height: 36, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Text("\(challenge.title) · quest")
                    .font(Typography.subtext)
                    .foregroundStyle(ink2)
                    .lineLimit(1)
            }

            HStack(alignment: .bottom) {
                if passed {
                    Text("Done")
                        .font(Typography.display)
                        .foregroundStyle(accent)
                        .transition(.scale(scale: 0.7, anchor: .bottomLeading).combined(with: .opacity))
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(streak)")
                            .font(Typography.display)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(streak == 1 ? "day" : "days")
                            .font(Typography.cardTitle)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(streak) day streak")
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(passed ? "Reached" : "Flag on")
                        .font(Typography.caption)
                        .foregroundStyle(ink2)
                    Text("day \(goal)")
                        .font(Typography.cardTitle)
                        .monospacedDigit()
                }
                .fixedSize()
                .padding(.bottom, 6)
            }
            .frame(height: 92, alignment: .bottom)
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .animation(.timingCurve(0.3, 1.4, 0.5, 1, duration: 0.7), value: streak)
            .animation(.timingCurve(0.3, 1.4, 0.5, 1, duration: 0.6), value: passed)

            status
                .font(Typography.subtext)
                .foregroundStyle(ink2)
                .padding(.top, 10)
        }
    }

    /// "Day 9 of 21 · 5 more to Streaker Protect 2", the numbers in ink.
    private var status: Text {
        if challenge.outcome == .passed { return Text("You reached the flag on day \(goal).") }
        if challenge.outcome == .failed { return Text("This quest has ended.") }
        let day = Text("Day ") + Text("\(min(todayIndex, goal))") + Text(" of \(goal)")
        guard let next = nextReward else { return day }
        let left = max(next.unlockDays - challenge.streak, 0)
        return day + Text(" · ") + Text("\(left)") + Text(" more to \(next.name)")
    }

    // MARK: The model's contents

    private var scene: QuestScene {
        QuestScene(accent: accent, tag: riderTag, flag: flag)
    }

    private var riderTag: String {
        if challenge.outcome == .passed { return "Made it!" }
        if challenge.outcome == .failed { return "Ended" }
        let day = min(todayIndex, goal)
        if let log = challenge.log(on: Day.today) { return log.kept ? "Day \(day) ✓" : "Slipped" }
        return "Day \(day)"
    }

    /// Stops the rider has passed: every day before today, and today once it's kept.
    private var stops: Int {
        if challenge.outcome == .passed { return goal }
        let keptToday = challenge.log(on: Day.today)?.kept == true
        return min(goal, todayIndex - 1 + (keptToday ? 1 : 0))
    }

    private var riderAt: Double { Double(stops) / Double(goal) }

    private var nextReward: ChallengeReward? {
        ChallengeReward.all.filter { !challenge.isUnlocked($0) }.min { $0.unlockDays < $1.unlockDays }
    }

    /// Today's day number, 1-based, capped one past the goal.
    private var todayIndex: Int {
        let days = Day.distance(from: challenge.startDate, to: Day.today)
        return min(max(days + 1, 1), challenge.goalDays + 1)
    }

    // MARK: The floating bar

    private var asking: Bool {
        challenge.outcome == .active && challenge.log(on: Day.today) == nil && note == nil
    }

    private var bar: some View {
        let (title, line) = barText
        return VStack(spacing: 13) {
            HStack(spacing: 12) {
                avatar
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(Typography.button)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    Text(line)
                        .font(Typography.caption)
                        .foregroundStyle(asking ? ink2 : (photoTheme?.cream ?? Theme.ink))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .id(title + line)
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .identity))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                barAction
            }
            .padding(.leading, 4)
            .padding(.trailing, 2)
            .animation(.timingCurve(0.3, 1.4, 0.5, 1, duration: 0.5), value: title + line)

            if asking {
                HStack(spacing: 6) {
                    AsyncButton(label: "Yes, I did!", tone: accent, stretches: true, instant: true, showsLine: false, compact: true) {
                        send(kept: true, chip: 0, text: challenge.kind.winLabel)
                    }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("quest")) } action: { chipFrames[0] = $0 }
                    AsyncButton(label: challenge.kind.slipLabel, tone: photoTheme?.cream ?? .white.opacity(0.78), ink: Theme.ink, stretches: true, instant: true, showsLine: false, compact: true) {
                        send(kept: false, chip: 1, text: challenge.kind.slipLabel)
                    }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("quest")) } action: { chipFrames[1] = $0 }
                }
                .transition(.opacity)
            }
        }
        .padding(14)
        .background { glass }
        .animation(.snappy, value: asking)
    }

    private var barText: (String, String) {
        let day = min(todayIndex, goal)
        if challenge.outcome == .passed { return ("Quest complete!", "You reached the flag.") }
        if challenge.outcome == .failed {
            return challenge.rescue == nil
                ? ("This quest has ended", "Every day counts. Try it again when you're ready.")
                : ("Open your Protect chest?", "It puts the missed day back on the path.")
        }
        if let log = challenge.log(on: Day.today) {
            return log.kept ? ("Day \(day) logged", wonLine) : ("Slip logged for today", "Tomorrow's a fresh day on the path.")
        }
        if note != nil { return ("Day \(day)", "Sending…") }
        return ("Day \(day)", challenge.todayQuestion)
    }

    private var avatar: some View {
        Group {
            if challenge.outcome == .passed {
                LottieArt("RewardTrophy").frame(width: 30, height: 40)
            } else {
                Text("\(min(todayIndex, goal))")
                    .font(Typography.button)
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
        }
        .frame(width: 44, height: 44)
        .background(Circle().fill(challenge.outcome == .passed ? Color.white : accent))
        .overlay(Circle().fill(LinearGradient(colors: [.white.opacity(0.3), .clear, .black.opacity(0.14)], startPoint: .top, endPoint: .bottom)))
        .accessibilityHidden(true)
    }

    @ViewBuilder private var barAction: some View {
        if challenge.outcome == .passed {
            AsyncButton(label: "See it", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false, compact: true) { onEnded(.completed) }
        } else if challenge.outcome == .failed {
            if let rescue = challenge.rescue {
                AsyncButton(label: "Open", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false, compact: true) {
                    withAnimation(.snappy) { challenge.use(rescue, in: context) }
                    try? context.save()
                    celebrate()
                }
            } else {
                AsyncButton(label: "Result", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false, compact: true) {
                    ChallengeReminders.cancel(challenge)
                    onEnded(.failed)
                }
            }
        }
    }

    /// Liquid-glass-like: frosted, a bright rim, a soft blue-grey shadow.
    private var glass: some View {
        let shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        return ZStack {
            shape.fill(.ultraThinMaterial)
            // On a photograph: the photograph's glass (its deep shade, a faint rim), no white veil.
            shape.fill(photoTheme.map { $0.deep.opacity(0.28) } ?? .white.opacity(0.58))
            shape.strokeBorder(LinearGradient(colors: photoTheme.map { [$0.cream.opacity(0.28), $0.cream.opacity(0.08)] } ?? [.white.opacity(0.95), .white.opacity(0.4)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
        .shadow(color: photoTheme == nil ? Color(hex: 0x16345C).opacity(0.3) : .clear, radius: 20, y: 14)
    }

    private var wonLine: String {
        guard let next = nextReward else { return "\(challenge.streak)-day streak" }
        let left = max(next.unlockDays - challenge.streak, 0)
        return "\(challenge.streak)-day streak · \(left) more to \(next.name)"
    }

    // MARK: A log on its way

    @ViewBuilder private var flyingNote: some View {
        if let note {
            Text(note.text)
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 13)
                .frame(height: 38)
                .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white), in: Capsule())
                .shadow(color: (photoTheme?.deep ?? Theme.ink).opacity(0.35), radius: 12, y: 12)
                .scaleEffect(note.go ? 0.92 : 1)
                .position(note.go ? note.to : note.from)
                .animation(.timingCurve(0.3, 1.15, 0.4, 1, duration: 0.62), value: note.go)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// The answer leaves its button, flies to the rider and becomes its tag; then the day is logged and
    /// the rider hops on (a kept day) and the bar says how it went.
    private func send(kept: Bool, chip: Int, text: String) {
        guard note == nil else { return }
        let side = stageFrame.width
        let u = QuestRoad.shared.point(motion.ride)
        let m = motion.transform(size: side)
        let rider = QuestMotion.project(m, u.x * side / 1000, u.y * side / 1000, z: 34 * side / 405)
        let to = CGPoint(x: stageFrame.minX + rider.x, y: stageFrame.minY + rider.y - 96)
        let from = chipFrames[chip].map { CGPoint(x: $0.midX, y: $0.midY) } ?? to
        let id = Int(Date.now.timeIntervalSince1970 * 1000)
        BoardSound.play(.questWhoosh)
        if reduceMotion {
            land(kept: kept, text: text)
            return
        }
        note = Note(id: id, text: text, from: from, to: to, go: false)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(30))
            if note?.id == id { note?.go = true }
            try? await Task.sleep(for: .milliseconds(610))
            note = nil
            land(kept: kept, text: text)
        }
    }

    private func land(kept: Bool, text: String) {
        withAnimation(.timingCurve(0.3, 1.4, 0.5, 1, duration: 0.5)) { flag = text }
        BoardSound.play(.questTick)
        log(kept: kept)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2500))
            withAnimation(.timingCurve(0.3, 1.4, 0.5, 1, duration: 0.5)) { flag = nil }
        }
    }

    // MARK: Logging

    private func log(kept: Bool) {
        withAnimation(.snappy) { challenge.record(kept: kept, in: context) }
        try? context.save()
        if kept {
            celebrate()
            if challenge.outcome == .passed { ChallengeReminders.cancel(challenge) }
        } else if challenge.outcome == .failed, challenge.rescue == nil {
            ChallengeReminders.cancel(challenge)
        }
    }

    private func celebrate() {
        confetti += 1
        hops += 1
        motion.go(to: riderAt)
        if challenge.outcome == .passed { BoardSound.play(.questBell) } else { BoardSound.play(.searchOpen) }
    }
}
