import SwiftUI

// Construct Design · loop, ported to SwiftUI for a finished challenge. Its motion is tuned by hand:
// leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=loop

/// A finished challenge (passed or failed) as a pile of prints you leaf through, one piece of the result
/// on each: the result, the best streak, the days kept, how much was achieved, the dates, and what's next.
/// The whole screen takes its colour from the print on top, and what that print says is set large on
/// that colour. Flick the top print: it follows your finger, keeps the speed and direction you gave it,
/// spins off and tucks under the pile while the next one rises. Double-tap it (or press the sticker button)
/// and a sticker is slapped on and stays: 🎉 for a pass, 😢 for a fail. The fan button spreads the pile like a hand of cards; tap one
/// to bring it up. The round arrow pulls "what's next" up, with Try Again / Start Another on it.
/// Left alone it leafs itself every five seconds and a sticker lands now and then, silently. It stops for
/// six seconds after a touch. Reduce Motion: prints change places without flying; nothing plays itself.
struct ResultLoop: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let challenge: PersonalChallenge
    let onRetry: (ChallengeKind) -> Void
    let onBack: () -> Void

    init(challenge: PersonalChallenge, onRetry: @escaping (ChallengeKind) -> Void, onBack: @escaping () -> Void) {
        self.challenge = challenge
        self.onRetry = onRetry
        self.onBack = onBack
    }

    enum Slot: String, CaseIterable, Hashable {
        case result, streak, kept, achieved, dates, next
    }

    struct Card {
        let slot: Slot
        /// Its name on the fanned pile.
        let tag: String
        let title: String
        let meta: String
        let metaSub: String
        let line: String
        /// The screen's colour while it's on top, and the text on it.
        let field: Color
        let ink: Color
        let tilt: Double
        let nudge: Double
        var takesStickers: Bool { slot != .next }
    }

    private struct Fly: Equatable {
        let slot: Slot
        let x, y, r: Double
    }

    struct Sticker: Identifiable, Equatable {
        let id: Int
        let x, y, r: Double
        let emoji: String
    }

    /// Where a print lies, and how dark it is in the pile's shade.
    private struct Pose: Equatable {
        var x, y, r, s, dim: Double
    }

    /// The reference's spring, cubic-bezier(.3, 1.36, .5, 1).
    static func spring(_ duration: Double) -> Animation { .timingCurve(0.3, 1.36, 0.5, 1, duration: duration) }
    private static let printSize = CGSize(width: 303, height: 396)

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var order: [Slot] = Slot.allCases
    @State private var drag: CGPoint?
    @State private var fly: Fly?
    @State private var fan = false
    @State private var stickers: [Slot: [Sticker]] = [:]
    @State private var sent: [Slot: Int] = [:]
    @State private var touched = Date.distantPast
    @State private var lastTap = Date.distantPast
    @State private var seed = 7
    @State private var stickerKey = 10
    @State private var landed = 0
    @State private var picked = 0

    private var passed: Bool { challenge.outcome == .passed }
    /// What friends of the result send: a celebration for a pass, a sad face for a fail.
    private var sticker: String { passed ? "🎉" : "😢" }
    private var stickerName: String { passed ? "celebration" : "sad" }
    private var accent: Color { ChallengeStyle.accent(challenge.gradientIndex) }
    private var cards: [Card] { makeCards() }
    private func card(_ slot: Slot) -> Card { cards.first { $0.slot == slot } ?? cards[0] }
    /// Who the screen shows: the next print as soon as the top one leaves.
    private var shown: Card { card(fly != nil && order.count > 1 ? order[1] : order[0]) }

    var body: some View {
        GeometryReader { geo in
            // The design's 393 × 852 screen; under the safe area that's about 760 tall.
            let k = min(1, geo.size.height / 760)
            ZStack(alignment: .top) {
                header
                    .padding(.top, 6)

                pile
                    .frame(width: Self.printSize.width, height: Self.printSize.height)
                    .scaleEffect(k)
                    .position(x: geo.size.width / 2, y: (64 + Self.printSize.height / 2) * k)

                words
                    .padding(.horizontal, 24)
                    .padding(.top, 508 * k)

                bar
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 10)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .foregroundStyle(shown.ink)
        .background { field.ignoresSafeArea() }
        // The status bar reads on the field: light on dark colours, dark on the yellow.
        .preferredColorScheme(shown.ink == .white ? .dark : .light)
        .sensoryFeedback(.impact(weight: .light), trigger: landed)
        .sensoryFeedback(.selection, trigger: picked)
        .task { await idle() }
    }

    // MARK: Field

    /// The print on top's colour, with a soft light from the top left and a dark corner bottom right.
    private var field: some View {
        shown.field
            .overlay(RadialGradient(colors: [.white.opacity(0.2), .white.opacity(0)], center: UnitPoint(x: 0.18, y: 0), startRadius: 0, endRadius: 420))
            .overlay(RadialGradient(colors: [.black.opacity(0.26), .black.opacity(0)], center: UnitPoint(x: 0.8, y: 1.08), startRadius: 0, endRadius: 420))
            .animation(reduced ? nil : .timingCurve(0.3, 0.7, 0.3, 1, duration: 0.55), value: shown.slot)
    }

    // MARK: Header

    private var header: some View {
        let kept = challenge.daysCompleted, goal = challenge.effectiveGoal
        return HStack(alignment: .top, spacing: 10) {
            Button(action: onBack) {
                Image(systemName: "arrow.left")
                    .font(Typography.button)
                    .frame(width: 36, height: 36, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            VStack(alignment: .leading, spacing: 1) {
                Text(challenge.title)
                    .font(Typography.subtext)
                Text("\(passed ? "Passed" : "Failed") · \(challenge.startDate.challengeDay) – \(challenge.finishedDate.challengeDay)")
                    .font(Typography.caption)
                    .opacity(0.72)
            }
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                if goal <= 10 {
                    HStack(spacing: 3) {
                        ForEach(0..<goal, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 2)
                                .frame(width: 5, height: 12)
                                .opacity(i < kept ? 1 : 0.28)
                        }
                    }
                    .padding(.trailing, 6)
                    .accessibilityHidden(true)
                }
                Text("\(kept) of \(goal)")
                    .font(Typography.caption)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .contentTransition(.numericText())
            }
            .fixedSize()
            .layoutPriority(1)
            .padding(.top, 9)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(kept) of \(goal) days kept")
        }
        .foregroundStyle(photoTheme?.cream ?? Color.primary)
        .padding(.leading, 20)
        .padding(.trailing, 24)
    }

    // MARK: The pile

    private var pile: some View {
        let pull: Double = drag.map { Double(min(1, hypot($0.x, $0.y) / 150)) } ?? (fly != nil ? 1 : 0)
        return ZStack {
            // The pile's shadow on the field.
            Ellipse()
                .fill(.black.opacity(0.34))
                .frame(width: Self.printSize.width + 12, height: 60)
                .blur(radius: 22)
                .offset(y: Self.printSize.height / 2 + 4)
                .opacity(fan ? 0 : 1)
                .animation(.easeInOut(duration: 0.5), value: fan)

            ForEach(Slot.allCases, id: \.self) { slot in
                let d = order.firstIndex(of: slot) ?? 0
                let at = pose(card(slot), depth: d, pull: pull)
                printCard(card(slot), depth: d)
                    .overlay {
                        Color(hex: 0x0A0A0A)
                            .opacity(at.dim)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .allowsHitTesting(false)
                    }
                    .scaleEffect(at.s)
                    .rotationEffect(.degrees(at.r))
                    .offset(x: at.x, y: at.y)
                    .zIndex(fly?.slot == slot ? Double(Slot.allCases.count + 2) : fan ? Double(d + 1) : Double(Slot.allCases.count - d))
                    .animation(animation(for: slot, depth: d), value: at)
            }
        }
        .contentShape(Rectangle())
        .gesture(flick, isEnabled: !fan)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("The result, as prints. On top: \(shown.title). \(shown.line)")
        .accessibilityAdjustableAction { direction in
            touch()
            leaf(dx: direction == .increment ? 1 : -1, dy: -0.25, speed: 1, from: .zero, gesture: true)
        }
        .accessibilityAction(named: "Send a \(stickerName) sticker") { stampFront(gesture: true) }
        .accessibilityAction(named: fan ? "Gather the prints" : "Fan the prints out") { toggleFan() }
    }

    private func pose(_ card: Card, depth d: Int, pull: Double) -> Pose {
        let n = Double(Slot.allCases.count)
        var x = d == 0 ? 0 : card.nudge
        var y = d == 0 ? 0 : Double(d) * 7 - 2
        var r = d == 0 ? card.tilt * 0.25 : card.tilt
        var s = 1 - Double(d) * 0.035
        if d == 1 && pull > 0 {
            x *= 1 - pull
            y *= 1 - pull
            r = r * (1 - pull) + card.tilt * 0.25 * pull
            s += 0.035 * pull
        }
        if d == 0, let drag {
            x = Double(drag.x)
            y = Double(drag.y)
            r = card.tilt * 0.25 + Double(drag.x) * 0.055
            s = 1.035
        }
        if let fly, fly.slot == card.slot {
            x = fly.x
            y = fly.y
            r = fly.r
            s = 1
        }
        if fan {
            let a = (Double(d) - (n - 1) / 2) * 11.5
            x = sin(a * .pi / 180) * 370
            y = (1 - cos(a * .pi / 180)) * 370 - 6
            r = a
            s = 0.62
        }
        let dim = fan || d == 0 || fly?.slot == card.slot ? 0 : min(0.26, Double(d) * 0.09) * (d == 1 ? 1 - pull : 1)
        return Pose(x: x, y: y, r: r, s: s, dim: dim)
    }

    private func animation(for slot: Slot, depth d: Int) -> Animation? {
        if reduced { return nil }
        if d == 0 && drag != nil { return nil }
        if fly?.slot == slot { return .timingCurve(0.2, 0.7, 0.35, 1, duration: 0.3) }
        return Self.spring(0.62).delay(fan ? Double(d) * 0.038 : 0)
    }

    // MARK: A print

    /// White border, real paper edge and shadow; the stickers ride on it; in the fan, its name.
    private func printCard(_ card: Card, depth d: Int) -> some View {
        let top = d == 0 && !fan
        return face(card, top: top)
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            .overlay { sheen(top: top) }
            .padding(10)
            .frame(width: Self.printSize.width, height: Self.printSize.height)
            .background(Color(hex: 0xFDFDFB), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .background {
                // The paper's edge under it.
                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(hex: 0xD2D2CE)).offset(y: 2)
                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(hex: 0xE9E9E6)).offset(y: 1)
            }
            .shadow(color: .black.opacity(0.22), radius: 1, y: 3)
            .shadow(color: .black.opacity(top && drag != nil ? 0.42 : 0.32), radius: top && drag != nil ? 24 : 14, y: top && drag != nil ? 30 : 14)
            .overlay {
                ZStack(alignment: .topLeading) {
                    ForEach(stickers[card.slot] ?? []) { sticker in
                        EmojiSticker(sticker: sticker, emoji: sticker.emoji, reduced: reduced)
                            .position(x: Self.printSize.width * sticker.x / 100, y: Self.printSize.height * sticker.y / 100)
                    }
                }
                .frame(width: Self.printSize.width, height: Self.printSize.height)
                .allowsHitTesting(false)
            }
            .overlay(alignment: .bottomLeading) {
                if fan {
                    Button { bringUp(card.slot) } label: {
                        Text(card.tag)
                            .font(Typography.button)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Color(hex: 0x0C0C0E).opacity(0.62), in: Capsule())
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(.leading, 22)
                            .padding(.bottom, 20)
                            .frame(width: Self.printSize.width, height: Self.printSize.height, alignment: .bottomLeading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Bring \(card.tag) to the top")
                }
            }
    }

    /// A glint across the picture that slides as the print is dragged sideways.
    private func sheen(top: Bool) -> some View {
        GeometryReader { g in
            LinearGradient(stops: [
                .init(color: .white.opacity(0), location: 0.34),
                .init(color: .white.opacity(0.2), location: 0.47),
                .init(color: .white.opacity(0), location: 0.6),
            ], startPoint: UnitPoint(x: 0, y: 0.3), endPoint: UnitPoint(x: 1, y: 0.7))
            .frame(width: g.size.width * 2.6)
            // background-position 60% of a 260% band, moving 0.35% per point of drag.
            .offset(x: -g.size.width * 1.6 * (0.6 - (top ? Double(drag?.x ?? 0) * 0.35 / 100 : 0)))
        }
        .blendMode(.screen)
        .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func face(_ card: Card, top: Bool) -> some View {
        switch card.slot {
        case .result: resultFace(top: top)
        case .streak: streakFace
        case .kept: keptFace
        case .achieved: achievedFace
        case .dates: datesFace
        case .next: nextFace(top: top)
        }
    }

    /// The result: the character on the challenge's own colours, the coin or the sad face in the corner.
    private func resultFace(top: Bool) -> some View {
        ZStack {
            ChallengeStyle.gradient(challenge.gradientIndex)
            LottieArt(passed ? "Celebrate" : "Dislike", animates: top)
                .frame(height: 280)
                .offset(y: 40)
            VStack(alignment: .leading, spacing: 0) {
                LottieArt(passed ? "Coin" : "Sad", animates: top)
                    .frame(width: 64, height: 64)
                Spacer()
                Text(passed ? "PASSED" : "FAILED")
                    .font(Typography.numeral(28))
                    .foregroundStyle(.white)
            }
            .padding(18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityHidden(true)
    }

    /// The streak flame's colour on this print: blue when the challenge failed, green when it passed.
    private var flameTone: Color { passed ? Color(hex: 0x10B981) : Color(hex: 0x2F6BFF) }

    /// The best streak, set in words on black, the second line in the flame's colour, and Construct's
    /// streak flame burning for the week that run ended in.
    private var streakFace: some View {
        let n = challenge.bestStreak
        return VStack(alignment: .leading, spacing: 6) {
            Text("\(n) day\(n == 1 ? "" : "s")")
                .font(Typography.numeral(48))
                .foregroundStyle(.white)
            Text("in a row.")
                .font(Typography.numeral(48))
                .foregroundStyle(flameTone)
            StreakFlame(week: bestWeek, streak: n, tone: flameTone, showsCount: false, onColor: true, flameScale: 1.15)
                .fixedSize()
                .scaleEffect(0.75)
                .frame(width: 186, height: 182)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 6) {
                Image(systemName: "flame.fill")
                Text("Best streak · \(challenge.title)")
            }
            .font(Typography.caption)
            .foregroundStyle(.white.opacity(0.6))
        }
        .padding(.top, 22)
        .padding(.horizontal, 20)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(hex: 0x121214))
        .accessibilityHidden(true)
    }

    /// The week (Monday to Sunday) the best run ended in: kept days, missed days inside the challenge,
    /// and the days outside it left pale.
    private var bestWeek: [StreakFlame.Day] {
        let days = challengeDays
        var calendar = Day.calendar
        calendar.firstWeekday = 2
        var bestEnd = days.last ?? Day.local(challenge.startDate), best = 0, run = 0
        for day in days {
            run = challenge.kept(on: Day.key(of: day, calendar: calendar)) ? run + 1 : 0
            if run > best { best = run; bestEnd = day }
        }
        guard let monday = calendar.dateInterval(of: .weekOfYear, for: bestEnd)?.start,
              let first = days.first, let last = days.last else { return Array(repeating: .todo, count: 7) }
        return (0..<7).map { i in
            let day = calendar.date(byAdding: .day, value: i, to: monday) ?? monday
            if challenge.kept(on: Day.key(of: day, calendar: calendar)) { return .done }
            if day >= calendar.startOfDay(for: first) && day <= calendar.startOfDay(for: last) { return .missed }
            return .todo
        }
    }

    /// Days kept: the count, then a dot per day (a tick when kept, a cross when slipped, a ring when not logged).
    private var keptFace: some View {
        let days = challengeDays
        let columns = 7
        let rows = max(1, Int(ceil(Double(days.count) / Double(columns))))
        let dot = min(26.0, max(10, (210 - Double(rows - 1) * 6) / Double(rows)))
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(challenge.daysCompleted)/\(challenge.effectiveGoal)")
                .font(Typography.numeral(56))
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            Text("days kept")
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            Spacer(minLength: 10)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(dot), spacing: 6), count: columns), alignment: .leading, spacing: 6) {
                ForEach(days, id: \.self) { day in
                    dayDot(day, size: dot)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(hex: 0xF4F2ED))
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func dayDot(_ day: Date, size: Double) -> some View {
        if let log = challenge.log(on: Day.key(of: day)) {
            Image(systemName: log.kept ? "checkmark" : "xmark")
                .font(Typography.caption)
                .fontWeight(.bold)
                .foregroundStyle(log.kept ? Color.white : (photoTheme?.soft ?? Theme.subtle))
                .frame(width: size, height: size)
                .background(log.kept ? accent : (photoTheme?.cream ?? Theme.ink).opacity(0.08), in: Circle())
        } else {
            Circle()
                .strokeBorder((photoTheme?.cream ?? Theme.ink).opacity(0.18), lineWidth: 1.5)
                .frame(width: size, height: size)
        }
    }

    /// Achieved: a ring in the challenge's colour round the percentage.
    private var achievedFace: some View {
        let share = min(1, max(0, challenge.achieved))
        return ZStack {
            Color(hex: 0xF6F4EF)
            Circle()
                .stroke((photoTheme?.cream ?? Theme.ink).opacity(0.08), lineWidth: 18)
                .frame(width: 200, height: 200)
            Circle()
                .trim(from: 0, to: max(0.001, share))
                .stroke(accent, style: StrokeStyle(lineWidth: 18, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 200, height: 200)
            VStack(spacing: 0) {
                Text("\(Int((share * 100).rounded()))%")
                    .font(Typography.numeral(48))
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                Text("achieved")
                    .font(Typography.subtext)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
        }
        .accessibilityHidden(true)
    }

    /// The dates, like a ticket: started, ended, and how long it ran.
    private var datesFace: some View {
        // Start and finish are day keys.
        let weekday: (Date) -> String = { Day.local($0).formatted(.dateTime.weekday(.wide)) }
        return VStack(alignment: .leading, spacing: 0) {
            Eyebrow("Started", color: (photoTheme?.soft ?? Theme.subtle))
            Text(challenge.startDate.challengeDay)
                .font(Typography.numeral(48))
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            Text(weekday(challenge.startDate))
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            Image(systemName: "arrow.down")
                .font(Typography.cardTitle)
                .foregroundStyle(accent)
                .padding(.vertical, 14)
            Eyebrow("Ended", color: (photoTheme?.soft ?? Theme.subtle))
            Text(challenge.finishedDate.challengeDay)
                .font(Typography.numeral(48))
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            Text(weekday(challenge.finishedDate))
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            Spacer(minLength: 0)
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(hex: 0xEEF4FA))
        .accessibilityHidden(true)
    }

    /// What's next: a dark print with viewfinder corners and the button to go again.
    private func nextFace(top: Bool) -> some View {
        ZStack {
            Color(hex: 0x1D1E22)
                .overlay(RadialGradient(colors: [.white.opacity(0.09), .white.opacity(0)], center: UnitPoint(x: 0.5, y: 0.4), startRadius: 0, endRadius: 200))
            Corners()
                .stroke(.white.opacity(0.7), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .padding(14)
            VStack(spacing: 4) {
                Text("Your next one")
                    .font(Typography.caption)
                    .opacity(0.6)
                Text(passed ? "Go again" : "Try again")
                    .font(Typography.numeral(40))
                Text(passed ? "Start another and keep it going" : "Start \(challenge.title) again")
                    .font(Typography.subtext)
                    .opacity(0.7)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 24)
            }
            .foregroundStyle(.white)
            .offset(y: -34)
            AsyncButton(label: passed ? "Start Another" : "Try Again", symbol: "arrow.right", tone: .white, ink: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false) {
                onRetry(challenge.kind)
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 26)
            .allowsHitTesting(top)
        }
    }

    // MARK: Words on the field

    private var words: some View {
        VStack(alignment: .leading, spacing: 12) {
            if fan {
                Text("Your run")
                    .font(Typography.numeral(52))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("Six prints: the result, your best streak, the days kept, how much you achieved, the dates and what's next. Tap one to bring it up.")
                    .font(Typography.button)
                    .opacity(0.94)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(shown.title)
                        .font(Typography.numeral(52))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(shown.meta)
                            .font(Typography.subtext)
                        Text(shown.metaSub)
                            .font(Typography.caption)
                            .opacity(0.7)
                    }
                    .fixedSize()
                }
                Text(shown.line)
                    .font(Typography.button)
                    .opacity(0.94)
                    .frame(maxWidth: 330, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // One block whose words swap at once and rise in from 22pt below (0.62s spring), so the old
        // and new never show together.
        .keyframeAnimator(initialValue: Rise(), trigger: fan ? "fan" : shown.slot.rawValue) { content, rise in
            content
                .opacity(reduced ? 1 : rise.opacity)
                .offset(y: reduced ? 0 : rise.y)
        } keyframes: { _ in
            KeyframeTrack(\.y) {
                MoveKeyframe(22)
                CubicKeyframe(0, duration: 0.62)
            }
            KeyframeTrack(\.opacity) {
                MoveKeyframe(0)
                LinearKeyframe(1, duration: 0.3)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: The floating controls

    private var bar: some View {
        let count = sent[shown.slot] ?? 0
        let canSend = shown.takesStickers && !fan
        return HStack(spacing: 14) {
            Button(action: toggleFan) {
                FanGlyph()
                    .stroke(fan ? shown.field : shown.ink, style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                    .frame(width: 25, height: 25)
                    .frame(width: 54, height: 54)
                    .background { glass(filled: fan) }
            }
            .buttonStyle(GlassPress())
            .accessibilityLabel(fan ? "Gather the prints" : "Fan the prints out")
            .accessibilityAddTraits(fan ? .isSelected : [])

            Button { touch(); stampFront(gesture: true) } label: {
                HStack(spacing: 8) {
                    Text(sticker)
                        .font(Typography.cardTitle)
                    Text("\(count)")
                        .font(Typography.button)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(Self.spring(0.6), value: count)
                }
                .foregroundStyle(photoTheme?.cream ?? Color(hex: 0x121214))
                .padding(.leading, 18)
                .padding(.trailing, 22)
                .frame(minWidth: 116, minHeight: 54)
                .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white), in: Capsule())
                .shadow(color: .black.opacity(0.2), radius: 11, y: 10)
            }
            .buttonStyle(GlassPress())
            .disabled(!canSend)
            .opacity(canSend ? 1 : 0.38)
            .accessibilityLabel("Send a \(stickerName) sticker on this print, \(count) so far")

            Button { touch(); if fly == nil { bringUp(.next) } } label: {
                Image(systemName: "arrow.clockwise")
                    .font(Typography.button)
                    .fontWeight(.regular)
                    .frame(width: 54, height: 54)
                    .background { glass(filled: false) }
            }
            .buttonStyle(GlassPress())
            .accessibilityLabel(passed ? "Start another" : "Try again")
        }
        .frame(maxWidth: .infinity)
    }

    /// Liquid-glass-like round: a frosted disc with a bright rim (or, while the pile is fanned, solid ink).
    private func glass(filled: Bool) -> some View {
        ZStack {
            if filled {
                Circle().fill(shown.ink)
            } else {
                Circle().fill(.ultraThinMaterial)
                Circle().fill(.white.opacity(0.16))
                Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.1)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
            }
        }
        .shadow(color: .black.opacity(0.25), radius: 11, y: 10)
    }

    // MARK: Gestures

    /// The finger on the top print: it follows 1:1; let go fast (450 pt/s) or far (120 pt) and it flies.
    private var flick: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard fly == nil, !fan else { return }
                if drag == nil { touch() }
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) { drag = CGPoint(x: value.translation.width, y: value.translation.height) }
            }
            .onEnded { value in
                guard fly == nil, !fan else { drag = nil; return }
                let t = value.translation
                let dist = hypot(t.width, t.height)
                let vx = value.velocity.width / 1000, vy = value.velocity.height / 1000
                let speed = hypot(vx, vy)
                if dist < 6 {
                    drag = nil
                    // A double tap slaps a sticker where you tapped.
                    if Date.now.timeIntervalSince(lastTap) < 0.34 {
                        let x = min(88, max(12, value.location.x / Self.printSize.width * 100))
                        let y = min(90, max(10, value.location.y / Self.printSize.height * 100))
                        stamp(order[0], x: x, y: y, gesture: true)
                        lastTap = .distantPast
                    } else {
                        lastTap = .now
                    }
                    return
                }
                if speed > 0.45 || dist > 120 {
                    leaf(dx: speed > 0.45 ? vx : t.width, dy: speed > 0.45 ? vy : t.height, speed: max(speed, 0.5), from: CGPoint(x: t.width, y: t.height), gesture: true)
                } else {
                    withAnimation(reduced ? nil : Self.spring(0.62)) { drag = nil }
                    BoardSound.play(.loopBack)
                }
            }
    }

    // MARK: Actions

    private func touch() { touched = .now }

    private func random() -> Double {
        seed = (seed * 48271) % 2147483647
        return Double(seed) / 2147483647
    }

    /// Sends the top print off in a direction, at a speed, and tucks it under the pile.
    private func leaf(dx ux: Double, dy uy: Double, speed: Double, from: CGPoint, gesture: Bool) {
        guard fly == nil, !fan, let slot = order.first else { return }
        let len = max(0.0001, hypot(ux, uy))
        let dx = ux / len, dy = uy / len
        if gesture {
            BoardSound.loopFlick(speed)
            landed += 1
        }
        if reduced {
            drag = nil
            order.append(order.removeFirst())
            return
        }
        fly = Fly(slot: slot, x: Double(from.x) + dx * 470, y: Double(from.y) + dy * 470 - 30, r: dx * 24 + (dx >= 0 ? 10 : -10) + speed * dx * 8)
        drag = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(260))
            if order.first == slot { order.append(order.removeFirst()) }
            fly = nil
        }
    }

    private func stamp(_ slot: Slot, x: Double, y: Double, gesture: Bool) {
        guard card(slot).takesStickers else { return }
        stickerKey += 1
        let k = stickerKey
        let r = Double((k * 37) % 40 - 20)
        stickers[slot] = Array((stickers[slot] ?? []).suffix(5)) + [Sticker(id: k, x: x, y: y, r: r, emoji: sticker)]
        sent[slot, default: 0] += 1
        if gesture { BoardSound.play(.loopSlap) }
    }

    private func stampFront(gesture: Bool) {
        guard let slot = order.first else { return }
        let spot = edgeSpot()
        stamp(slot, x: spot.x, y: spot.y, gesture: gesture)
    }

    /// Where a sticker lands when nobody pointed: down the print's right edge, top or bottom, clear of its words
    /// (one sat on "0 days in a row.", 18 Dec). A double tap still puts it where the finger was.
    private func edgeSpot() -> (x: Double, y: Double) {
        (74 + random() * 14, random() < 0.5 ? 10 + random() * 16 : 72 + random() * 14)
    }

    private func bringUp(_ slot: Slot) {
        touch()
        order = [slot] + order.filter { $0 != slot }
        fan = false
        picked += 1
        BoardSound.play(.loopBring)
    }

    private func toggleFan() {
        touch()
        guard fly == nil else { return }
        fan.toggle()
        BoardSound.play(.loopRiffle)
    }

    /// Left alone, it leafs itself every five seconds and a sticker lands now and then, silently.
    private func idle() async {
        guard !reduced else { return }
        var beat = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            guard Date.now.timeIntervalSince(touched) >= 6, !fan, drag == nil else { continue }
            beat += 1
            if beat % 5 == 2 {
                let spot = edgeSpot()
                stamp(order[0], x: spot.x, y: spot.y, gesture: false)
            }
            if beat % 5 == 0 { leaf(dx: beat % 10 == 0 ? -1 : 1, dy: -0.32, speed: 0.9, from: .zero, gesture: false) }
        }
    }

    // MARK: The prints

    private var challengeDays: [Date] {
        let calendar = Day.calendar
        // The start and finish are day keys: their dates as local midnights here.
        let start = Day.local(challenge.startDate, calendar: calendar)
        let end = Day.local(challenge.finishedDate, calendar: calendar)
        let count = min(91, max(1, (calendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1))
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    private func makeCards() -> [Card] {
        let kept = challenge.daysCompleted, goal = challenge.effectiveGoal
        let missed = max(0, goal - kept)
        let pct = Int((min(1, max(0, challenge.achieved)) * 100).rounded())
        let best = challenge.bestStreak
        let length = challengeDays.count
        return [
            Card(slot: .result, tag: passed ? "Passed" : "Failed", title: passed ? "Passed" : "Failed",
                 meta: challenge.title, metaSub: challenge.finishedDate.challengeDay,
                 line: passed ? "Every day counted. Ready for the next one?" : "Habits take time to form. Try again!",
                 field: accent, ink: .white, tilt: -1.5, nudge: 0),
            Card(slot: .streak, tag: "Streak", title: "\(best) day\(best == 1 ? "" : "s")",
                 meta: "Best streak", metaSub: "in a row",
                 line: best >= goal ? "Not a day dropped from start to finish." : "Your longest run of days kept, one after another.",
                 field: Theme.Metric.orange, ink: .white, tilt: 4.5, nudge: 9),
            Card(slot: .kept, tag: "Days kept", title: "\(kept) of \(goal)",
                 meta: "Days kept", metaSub: "of \(goal)",
                 line: missed == 0 ? "Every day you set out to keep, kept." : "\(kept) kept, \(missed) missed or slipped. Each dot is a day.",
                 field: Theme.Metric.purple, ink: .white, tilt: -5, nudge: -10),
            Card(slot: .achieved, tag: "Achieved", title: "\(pct)%",
                 meta: "Achieved", metaSub: "of the goal",
                 line: pct >= 100 ? "All of it. The whole goal, done." : "\(pct)% of the \(goal) days you set out to keep.",
                 field: Theme.Metric.yellow, ink: Color(hex: 0x1C1405), tilt: 6.5, nudge: 7),
            Card(slot: .dates, tag: "Dates", title: "\(length) day\(length == 1 ? "" : "s")",
                 meta: challenge.startDate.challengeDay, metaSub: "to \(challenge.finishedDate.challengeDay)",
                 line: "From \(Day.local(challenge.startDate).formatted(.dateTime.weekday(.wide))) \(challenge.startDate.challengeDay) to \(Day.local(challenge.finishedDate).formatted(.dateTime.weekday(.wide))) \(challenge.finishedDate.challengeDay).",
                 field: Theme.Metric.blue, ink: .white, tilt: -7.5, nudge: -6),
            Card(slot: .next, tag: "Next", title: passed ? "Go again" : "Try again",
                 meta: challenge.title, metaSub: "any day",
                 line: passed ? "Ready for the next one? Start another and keep it going." : "Habits take time to form. Start again whenever you're ready.",
                 field: Color(hex: 0x16171A), ink: .white, tilt: 3, nudge: 8),
        ]
    }
}

// MARK: - Bits

/// An emoji sticker slapped onto a print, die-cut on white: from 2.5× and 18° off, to 0.84, to rest (0.42 s).
private struct EmojiSticker: View {
    let sticker: ResultLoop.Sticker
    let emoji: String
    let reduced: Bool
    @State private var slapped = false

    private struct Slap {
        var scale = 1.0
        var turn = 0.0
        var opacity = 1.0
    }

    var body: some View {
        Text(emoji)
            .font(Typography.numeral(40))
            .frame(width: 58, height: 58)
            .background(Circle().fill(.white))
            .shadow(color: .black.opacity(0.28), radius: 3, y: 3)
            .keyframeAnimator(initialValue: Slap(), trigger: slapped) { content, value in
                content
                    .scaleEffect(value.scale)
                    .rotationEffect(.degrees(sticker.r + value.turn))
                    .opacity(value.opacity)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    MoveKeyframe(2.5)
                    CubicKeyframe(0.84, duration: 0.23)
                    CubicKeyframe(1, duration: 0.19)
                }
                KeyframeTrack(\.turn) {
                    MoveKeyframe(-18)
                    CubicKeyframe(0, duration: 0.23)
                }
                KeyframeTrack(\.opacity) {
                    MoveKeyframe(0)
                    LinearKeyframe(1, duration: 0.23)
                }
            }
            .onAppear { if !reduced { slapped = true } }
    }
}

/// The words on the field rising in.
private struct Rise {
    var y = 0.0
    var opacity = 1.0
}

/// Three prints fanned, for the fan button.
private struct FanGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let k = min(rect.width, rect.height) / 24
        let card = CGRect(x: 8.2 * k, y: 5.5 * k, width: 9 * k, height: 12.5 * k)
        let shape = Path(roundedRect: card, cornerRadius: 1.8 * k)
        var path = Path()
        let turns: [(Double, CGPoint)] = [(-16, CGPoint(x: 8 * k, y: 19 * k)), (0, CGPoint.zero), (16, CGPoint(x: 17 * k, y: 19 * k))]
        for (angle, pivot) in turns {
            let turn = CGAffineTransform(translationX: pivot.x, y: pivot.y)
                .rotated(by: angle * .pi / 180)
                .translatedBy(x: -pivot.x, y: -pivot.y)
            path.addPath(shape, transform: turn)
        }
        return path.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

/// Viewfinder corners, 18pt each.
private struct Corners: Shape {
    func path(in rect: CGRect) -> Path {
        let l = 18.0
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + l)); path.addLine(to: CGPoint(x: rect.minX, y: rect.minY)); path.addLine(to: CGPoint(x: rect.minX + l, y: rect.minY))
        path.move(to: CGPoint(x: rect.maxX - l, y: rect.minY)); path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY)); path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + l))
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY - l)); path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY)); path.addLine(to: CGPoint(x: rect.minX + l, y: rect.maxY))
        path.move(to: CGPoint(x: rect.maxX - l, y: rect.maxY)); path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY)); path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - l))
        return path
    }
}

/// The floating buttons give to 92% on the spring.
private struct GlassPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(ResultLoop.spring(0.3), value: configuration.isPressed)
    }
}
