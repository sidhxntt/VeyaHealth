import SwiftData
import SwiftUI

// Every Mind tool in Construct Design's breathe frame (`BreathScreen`, Design/BreathKit.swift): the ✕ and
// title bar, the soft shape in a ring of 72 ticks, the rhythm strip rolling past its playhead, and the
// glass dock. Each keeps its own backdrop colours, its own content and what it saves. See DESIGN.md › Mind.

/// Sounds for a running clock: a tone at each new phase (rising in, falling out, soft on a hold). No tick
/// each second: that's only the soft tap you feel and the ring on the strip.
@MainActor
private func wire(_ clock: BreathClock) {
    clock.onSecond = nil
    clock.onPhase = { kind in
        switch kind {
        case .breatheIn: BoardSound.breath(.breatheIn)
        case .breatheOut: BoardSound.breath(.breatheOut)
        case .top, .low: BoardSound.breath(.hold)
        }
    }
}

private func clockText(_ seconds: Double) -> String {
    let s = max(0, Int(seconds))
    return "\(s / 60):\(String(format: "%02d", s % 60))"
}

/// Breathe's shape colours: cool on the way in and the hold after it, warm on the way out.
private let coolBreath = Color(hex: 0xBCD8FF)
private let warmBreath = Color(hex: 0xFFCDB6)

// MARK: - Breathe

/// A guided breathing session with nothing on screen but the breath. Box 4·4·4·4, Relax 4·7·8 or Even 5·5,
/// for three minutes; it starts as it opens and Pause stops everything where it is.
struct BreathingSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var clock = BreathClock()
    @State private var pattern = BreathPattern.box
    private let minutes = 3
    @State private var running = true
    @State private var finished = false

    private var total: Double { Double(minutes * 60) }

    var body: some View {
        let t = clock.t
        let m = pattern.at(t)
        let inward = m.phase.kind == .breatheIn || m.phase.kind == .top
        let fill = inward ? coolBreath : warmBreath
        let cycles = max(1, Int((total / pattern.cycle).rounded()))
        BreathScreen(
            backdrop: CalmBackdrop(colors: [Color(hex: 0x0E3433), MindStyle.deep, Color(hex: 0x24425F)]),
            bar: BreathBar(title: pattern.name, short: pattern.short, onClose: { dismiss() }),
            stage: BreathStage(fill: fill, level: m.level, echo: pattern.at(t - 0.35).level, wall: clock.wall,
                               progress: min(1, t / total), still: reduced) {
                VStack(spacing: 2) {
                    Text(finished ? "Well done" : running ? m.phase.word : "Paused")
                        .font(Typography.subtext)
                        .contentTransition(.opacity)
                    BreathCount(value: finished ? "\(m.cycle)" : "\(Int(ceil(m.left)))")
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.updatesFrequently)
            },
            meta: finished
                ? "\(m.cycle) calm breath\(m.cycle == 1 ? "" : "s"). Notice how you feel."
                : "Cycle \(min(cycles, m.cycle + 1)) of \(cycles)  ·  \(clockText(total - t)) left",
            strip: BreathStrip(t: t, level: { pattern.at($0).level },
                               labels: pattern.labels(from: t - 6, to: t + 16), fill: fill, pulse: clock.wall - clock.beatWall),
            dock: BreathDock(
                options: BreathPattern.all.map { BreathDock.Option(label: $0.label) },
                selected: BreathPattern.all.firstIndex(of: pattern) ?? 0,
                onSelect: { pattern = BreathPattern.all[$0]; clock.pattern = pattern },
                mainSymbol: finished ? "arrow.counterclockwise" : running ? "pause.fill" : "play.fill",
                mainLabel: finished ? "Breathe again" : running ? "Pause" : "Resume",
                onMain: { toggle() }
            )
        ) { EmptyView() }
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.4), trigger: clock.beat)
        .onChange(of: t >= total) { _, over in if over && running { finish() } }
        .onAppear {
            clock.pattern = pattern
            wire(clock)
            clock.running = true
            clock.start()
            CalmSound.shared.play()
        }
        .onDisappear {
            clock.stop()
            CalmSound.shared.stop()
        }
    }

    private func toggle() {
        if finished {
            finished = false
            clock.restartBreath()
            running = true
            CalmSound.shared.play()
        } else {
            running.toggle()
            if running { CalmSound.shared.play() } else { CalmSound.shared.stop() }
        }
        clock.running = running
    }

    private func finish() {
        running = false
        clock.running = false
        finished = true
        CalmSound.shared.stop()
    }
}

// MARK: - Panic SOS

/// Panic SOS: "You're safe" and a slow breath to follow (in 4, out 6, no holding) with words that explain
/// what's happening, then three things to see, then "How are you now?". Help lines and the trusted
/// contact stay at the bottom the whole time. Soft music plays.
struct PanicScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage(HealthDetails.key) private var detailsJSON = ""
    @AppStorage(ProfileKeys.gender) private var genderRaw = Gender.male.rawValue
    @State private var clock = BreathClock()
    @State private var phase = 0
    @State private var seen = 0
    @State private var fact = 0
    @State private var needHelp = false
    @State private var startedAt = 0.0

    private static let facts = [
        "What you're feeling is panic. It's frightening, and it isn't dangerous.",
        "Your racing heart is adrenaline, your body's alarm. It will settle.",
        "Panic peaks in about 10 minutes, then fades. You only need to ride it out.",
        "Long, slow breaths out tell your body it's safe.",
        "You don't have to fight it. Let it pass through, like a wave.",
    ]
    private let accent = Color(hex: 0xF0907A)
    private let pattern = BreathPattern.calm
    private let seeTrack = StepTrack(steps: [StepTrack.Step(count: 3, word: "See")])

    var body: some View {
        let t = clock.t
        let m = pattern.at(t)
        let breaths = Int((t - startedAt) / pattern.cycle)
        let seeing = phase == 1
        BreathScreen(
            backdrop: CalmBackdrop(colors: [Color(hex: 0x1A1F3D), Color(hex: 0x3A2D5C), Color(hex: 0x1F4F5C)], glow: accent, glow2: MindStyle.light),
            bar: BreathBar(title: "You're safe", short: phase == 0 ? "In 4 · out 6" : phase == 1 ? "Three things" : "Check in", onClose: { dismiss() }),
            stage: BreathStage(
                fill: seeing ? MindStyle.light : accent,
                level: seeing ? seeTrack.level(clock.pos) : m.level,
                echo: seeing ? seeTrack.level(clock.pos - 0.35) : pattern.at(t - 0.35).level,
                wall: clock.wall,
                progress: phase == 0 ? min(1, Double(breaths) / 3) : phase == 1 ? Double(seen) / 3 : 1,
                still: reduced
            ) {
                VStack(spacing: 2) {
                    switch phase {
                    case 0:
                        Text(m.phase.word).font(Typography.subtext)
                        BreathCount(value: "\(Int(ceil(m.left)))")
                    case 1:
                        Text("Things you can see").font(Typography.subtext).multilineTextAlignment(.center)
                        BreathCount(value: "\(3 - seen)")
                    default:
                        Text("How are you now?").font(Typography.button).multilineTextAlignment(.center)
                    }
                }
                .accessibilityElement(children: .combine)
            },
            meta: phase == 0 ? Self.facts[fact] : phase == 1 ? "Look around. Say them out loud if you can: their colour, their shape." : "",
            strip: seeing
                ? BreathStrip(t: clock.pos, level: { seeTrack.level($0) }, labels: seeTrack.labels, fill: MindStyle.light, pulse: clock.wall - clock.beatWall, px: 60)
                : BreathStrip(t: t, level: { pattern.at($0).level }, labels: pattern.labels(from: t - 6, to: t + 16), fill: accent, pulse: clock.wall - clock.beatWall),
            dock: BreathDock(
                options: [],
                selected: 0,
                status: phase == 0 ? (breaths >= 3 ? "A little calmer?" : "Breath \(min(breaths + 1, 3)) of 3")
                    : phase == 1 ? "\(seen) of 3 seen" : "Take your time",
                onSelect: { _ in },
                mainSymbol: phase == 0 ? "arrow.right" : phase == 1 ? (seen >= 3 ? "arrow.right" : "plus") : "checkmark",
                mainLabel: phase == 0 ? "I'm a little calmer" : phase == 1 ? (seen >= 3 ? "Next" : "I see one") : "Calmer now",
                mainEnabled: phase != 0 || breaths >= 3,
                onMain: { main() }
            )
        ) {
            VStack(spacing: 10) {
                if phase == 2 {
                    choice("Calmer now", symbol: "sun.max.fill") { dismiss() }
                    choice("Still panicky", symbol: "wind") {
                        withAnimation(.easeInOut(duration: 0.5)) { seen = 0; phase = 0 }
                        startedAt = clock.t
                    }
                    choice("I need someone", symbol: "phone.fill") { withAnimation(.snappy) { needHelp = true } }
                    if needHelp {
                        Text("Call now. It's free, and you don't have to explain anything well.")
                            .font(Typography.subtext)
                            .opacity(0.85)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .transition(.opacity)
                    }
                }
                helpRow
            }
            .padding(.top, 12)
        }
        .statusBarHidden(true)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.4), trigger: clock.beat)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(9))
                withAnimation(.easeInOut(duration: 0.6)) { fact = (fact + 1) % Self.facts.count }
            }
        }
        .onAppear {
            clock.pattern = pattern
            wire(clock)
            clock.running = true
            clock.start()
            CalmSound.shared.play()
        }
        .onDisappear {
            clock.stop()
            CalmSound.shared.stop()
        }
    }

    private func main() {
        switch phase {
        case 0:
            withAnimation(.easeInOut(duration: 0.5)) { phase = 1 }
            clock.jump(to: 0)
        case 1:
            if seen >= 3 {
                withAnimation(.easeInOut(duration: 0.5)) { phase = 2 }
            } else {
                withAnimation(.snappy) { seen += 1 }
                clock.target = Double(seen)
                if reduced { clock.jump(to: Double(seen)) }
            }
        default:
            dismiss()
        }
    }

    private func choice(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        AsyncButton(label: title, leadingSymbol: symbol, tone: .white.opacity(0.12), stretches: true, instant: true, showsLine: false, compact: true) {
            action()
        }
    }

    /// Help lines and the trusted contact, always at the bottom.
    private var helpRow: some View {
        let details = UserProfile.resolvedDetails(detailsJSON, gender: genderRaw)
        let contact = details.emergencyName.flatMap { name in details.emergencyPhone.map { (name, $0) } }
        return VStack(alignment: .leading, spacing: 8) {
            Text(needHelp ? "Talk to someone now" : "Need a person?")
                .font(Typography.caption)
                .fontWeight(.semibold)
                .opacity(0.75)
            if let contact {
                callPill(contact.0, detail: "Your trusted contact", number: contact.1, tint: MindStyle.accent)
            }
            HStack(spacing: 8) {
                ForEach(MindHelp.lines, id: \.self) { line in
                    callPill(line.name, detail: line.number, number: line.number, tint: line.name == "Emergency" ? Theme.Metric.red : Color.white.opacity(0.16))
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(BreathGlass(shape: RoundedRectangle(cornerRadius: 22, style: .continuous)))
        .animation(.snappy, value: needHelp)
    }

    private func callPill(_ title: String, detail: String, number: String, tint: Color) -> some View {
        Button {
            if let url = MindHelp.url(number) { openURL(url) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "phone.fill")
                    .font(Typography.caption)
                    .frame(width: 30, height: 30)
                    .background(.white.opacity(0.2), in: Circle())
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(Typography.caption)
                        .fontWeight(.bold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(detail)
                        .font(Typography.caption)
                        .opacity(0.85)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(tint, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(BreathPress(scale: 0.96))
        .accessibilityLabel("Call \(title), \(number)")
    }
}

// MARK: - Sleep sounds

/// Sleep sounds: the soft music with a timer (15, 30 or 60 min), keeping on with the screen locked or the
/// app closed, fading out over the last minute. The shape breathes 4·7·8 to fall asleep to; the ring
/// is the time left. Closing this screen leaves it playing; Mind's Today shows it with Stop.
struct SleepSoundsScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var clock = BreathClock()
    @State private var minutes = 30

    private let moon = Color(hex: 0xC7B8F5)
    private let pattern = BreathPattern.relax
    private let lengths = [15, 30, 60]

    var body: some View {
        let t = clock.t
        let m = pattern.at(t)
        let end = CalmSound.shared.sleepEnd
        let left = max(0, end.map { $0.timeIntervalSinceNow } ?? 0)
        BreathScreen(
            backdrop: CalmBackdrop(colors: [Color(hex: 0x0E1028), Color(hex: 0x231F4A), Color(hex: 0x14152E)], glow: moon, glow2: Color(hex: 0x7FA8E8)),
            bar: BreathBar(title: "Sleep sounds", short: end == nil ? "Soft music · \(minutes) min" : "Until \(end!.formatted(date: .omitted, time: .shortened))", onClose: { dismiss() }),
            stage: BreathStage(fill: moon, level: m.level, echo: pattern.at(t - 0.35).level, wall: clock.wall,
                               progress: end == nil ? 0 : left / max(CalmSound.shared.sleepLength, 1), still: reduced) {
                VStack(spacing: 2) {
                    Text(end == nil ? "Ready" : m.phase.word).font(Typography.subtext)
                    BreathCount(value: end == nil ? "\(minutes)" : clockText(left))
                }
                .accessibilityElement(children: .combine)
            },
            meta: end.map { "Soft music until \($0.formatted(date: .omitted, time: .shortened)), then it fades away. You can lock your phone or close the app." }
                ?? "Soft music to fall asleep to. It keeps playing with your phone locked, then fades out on its own.",
            strip: BreathStrip(t: t, level: { pattern.at($0).level }, labels: pattern.labels(from: t - 6, to: t + 16), fill: moon, pulse: clock.wall - clock.beatWall),
            dock: BreathDock(
                options: lengths.map { BreathDock.Option(label: "\($0) min") },
                selected: lengths.firstIndex(of: minutes) ?? 1,
                onSelect: { if end == nil { minutes = lengths[$0] } },
                mainSymbol: end == nil ? "play.fill" : "stop.fill",
                mainLabel: end == nil ? "Start" : "Stop",
                onMain: {
                    if end == nil { CalmSound.shared.startSleep(minutes: minutes) } else { CalmSound.shared.cancelSleep() }
                }
            )
        ) { EmptyView() }
        .onAppear {
            clock.pattern = pattern
            clock.running = true
            clock.start()
        }
        .onDisappear { clock.stop() }
    }
}

// MARK: - Ground

/// 5-4-3-2-1 grounding: one sense at a time. The shape (in the sense's colour) fills as you notice each
/// thing, the ring counts all fifteen, and the strip rolls one dot per thing through See, Touch, Hear,
/// Smell and Taste. The dock picks a sense; the white button notices one. Soft music plays.
struct GroundingScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var clock = BreathClock()
    @State private var step = 0
    @State private var noticed = 0

    private struct Sense { let count: Int; let words: String; let short: String; let symbol: String; let ideas: String; let color: Color }

    private let senses: [Sense] = [
        Sense(count: 5, words: "Things you can see", short: "See", symbol: "eye.fill", ideas: "A colour. A shape. Something small you hadn't noticed. Light on a wall.", color: Color(hex: 0x8ED3C7)),
        Sense(count: 4, words: "Things you can touch", short: "Touch", symbol: "hand.raised.fill", ideas: "Your feet on the floor. The fabric of your clothes. Something cool or smooth.", color: Color(hex: 0xA9C6F2)),
        Sense(count: 3, words: "Things you can hear", short: "Hear", symbol: "ear.fill", ideas: "A distant sound. Your own breathing. Something humming nearby.", color: Color(hex: 0xC7B8F5)),
        Sense(count: 2, words: "Things you can smell", short: "Smell", symbol: "nose.fill", ideas: "The air in the room. Your skin or clothes. A drink nearby.", color: Color(hex: 0xF5C6A9)),
        Sense(count: 1, words: "Thing you can taste", short: "Taste", symbol: "mouth.fill", ideas: "The taste in your mouth right now. A sip of water.", color: Color(hex: 0xF2D58B)),
    ]

    private var track: StepTrack { StepTrack(steps: senses.map { StepTrack.Step(count: $0.count, word: $0.short) }) }
    private var before: Int { senses.prefix(step).reduce(0) { $0 + $1.count } }
    private var done: Bool { step >= senses.count }

    var body: some View {
        let sense = senses[min(step, senses.count - 1)]
        let fill = done ? MindStyle.light : sense.color
        BreathScreen(
            backdrop: CalmBackdrop(colors: [Color(hex: 0x14333F), Color(hex: 0x1F4F5C), Color(hex: 0x2E3F66)]),
            bar: BreathBar(title: "Ground yourself", short: "5 · 4 · 3 · 2 · 1", onClose: { dismiss() }),
            stage: BreathStage(fill: fill, level: done ? 1 : track.level(clock.pos), echo: done ? 1 : track.level(clock.pos - 0.35),
                               wall: clock.wall, progress: Double(before + noticed) / track.total, still: reduced) {
                VStack(spacing: 2) {
                    if done {
                        Text("You're here").font(Typography.button)
                        Image(systemName: "checkmark").font(Typography.numeral(56))
                    } else {
                        Text(sense.words).font(Typography.subtext).multilineTextAlignment(.center)
                        BreathCount(value: "\(sense.count - noticed)")
                    }
                }
                .accessibilityElement(children: .combine)
            },
            meta: done ? "Notice your breathing now. A little slower? Your shoulders a little lower?" : sense.ideas,
            strip: BreathStrip(t: clock.pos, level: { track.level($0) }, labels: track.labels, fill: fill, pulse: clock.wall - clock.beatWall, px: 30),
            dock: BreathDock(
                options: senses.map { BreathDock.Option(label: $0.short, symbol: $0.symbol) },
                selected: min(step, senses.count - 1),
                onSelect: { go(to: $0) },
                mainSymbol: done ? "arrow.counterclockwise" : noticed >= sense.count ? "arrow.right" : "plus",
                mainLabel: done ? "Start again" : noticed >= sense.count ? "Next" : "I noticed one",
                onMain: { main() }
            )
        ) { EmptyView() }
        .sensoryFeedback(.impact(weight: .light), trigger: noticed)
        .sensoryFeedback(.success, trigger: step)
        .onAppear {
            wire(clock)
            clock.start()
            CalmSound.shared.play()
        }
        .onDisappear {
            clock.stop()
            CalmSound.shared.stop()
        }
    }

    private func place() {
        let value = Double(before + noticed)
        if reduced { clock.jump(to: value) } else { clock.target = value }
    }

    private func main() {
        if done { go(to: 0); return }
        let count = senses[step].count
        if noticed >= count {
            withAnimation(.easeInOut(duration: 0.5)) { step += 1; noticed = 0 }
            place()
            return
        }
        withAnimation(.snappy) { noticed += 1 }
        place()
        if noticed >= count {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(700))
                if step < senses.count, noticed >= senses[step].count {
                    withAnimation(.easeInOut(duration: 0.5)) { step += 1; noticed = 0 }
                    place()
                }
            }
        }
    }

    private func go(to index: Int) {
        withAnimation(.easeInOut(duration: 0.5)) { step = index; noticed = 0 }
        place()
    }
}

// MARK: - Thought check

/// A thought record, one question at a time: what happened, the thought (with the thinking traps to tag),
/// how much you believe it, a kinder thought, and how much you believe the first one now. The shape fills
/// as you write, or to how much you believe it; the ring and strip step through the five. Then a
/// before-and-after, saved as a journal entry.
struct ThoughtCheckScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var clock = BreathClock()
    @State private var page = 0
    @State private var situation = ""
    @State private var thought = ""
    @State private var traps: Set<String> = []
    @State private var before: Double = 70
    @State private var kinder = ""
    @State private var after: Double = 40
    @State private var saved = false
    @FocusState private var focused: Bool

    private struct Trap: Identifiable { let name: String; let detail: String; var id: String { name } }

    private static let trapList: [Trap] = [
        Trap(name: "All or nothing", detail: "If it's not perfect, it's a failure"),
        Trap(name: "Mind reading", detail: "Assuming what others think"),
        Trap(name: "Catastrophising", detail: "Jumping to the worst case"),
        Trap(name: "Should", detail: "\"I should\" or \"I must\""),
        Trap(name: "Labelling", detail: "\"I'm useless\" instead of \"I made a mistake\""),
        Trap(name: "Fortune telling", detail: "Predicting it'll go badly"),
    ]
    private static let words = ["What happened", "The thought", "Believe it", "A kinder way", "Believe it now"]
    private static let hints = [
        "Just the facts, like a camera would see it.",
        "What went through your mind, in your own words.",
        "How much do you believe it right now?",
        "What would you say to a friend who thought that? Kinder, and still true.",
        "",
    ]
    private let blue = Color(hex: 0xA9C6F2)
    private let pages = 5
    private var track: StepTrack { StepTrack(steps: ["Event", "Thought", "Belief", "Kinder", "Now"].map { StepTrack.Step(count: 1, word: $0) }) }

    private var canContinue: Bool {
        switch page {
        case 0: !situation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case 1: !thought.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case 3: !kinder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        default: true
        }
    }

    /// How full the shape is: how much you believe it, or how much you've written.
    private var level: Double {
        if saved { return after / 100 }
        switch page {
        case 2: return before / 100
        case 4: return after / 100
        case 0: return min(1, Double(situation.count) / 80)
        case 1: return min(1, Double(thought.count) / 80)
        default: return min(1, Double(kinder.count) / 80)
        }
    }

    var body: some View {
        let backButton: BreathBar.Action? = page > 0 && !saved ? BreathBar.Action(symbol: "arrow.uturn.backward", label: "Back", action: { back() }) : nil
        BreathScreen(
            backdrop: CalmBackdrop(colors: [Color(hex: 0x1C2C4A), Color(hex: 0x2E3F66), Color(hex: 0x1F6E66)], glow: blue, glow2: MindStyle.light),
            bar: BreathBar(title: "Thought check", short: saved ? "Saved" : "\(page + 1) of \(pages)", onClose: { dismiss() },
                           right: backButton),
            stage: BreathStage(fill: blue, level: level, echo: level, wall: clock.wall,
                               progress: saved ? 1 : Double(page) / Double(pages), still: reduced) {
                EmptyView()
            },
            // No stage here: just the question and your answer. How much you believe it shows over the slider.
            showsStage: false,
            meta: saved ? "\(after < before ? "Less hold now. " : "")Saved to your account. Rereading these on a hard day helps."
                : page == 4 ? "And now, how much do you believe “\(thought.trimmingCharacters(in: .whitespacesAndNewlines))”?" : Self.hints[page],
            strip: BreathStrip(t: clock.pos, level: { track.level($0) }, labels: track.labels, fill: blue, pulse: clock.wall - clock.beatWall, px: 64),
            dock: BreathDock(
                options: [],
                selected: 0,
                status: saved ? "Before \(Int(before))% → now \(Int(after))%" : "Question \(page + 1) of \(pages)",
                onSelect: { _ in },
                mainSymbol: saved ? "checkmark" : page == pages - 1 ? "checkmark" : "arrow.right",
                mainLabel: saved ? "Done" : page == pages - 1 ? "Save" : "Continue",
                mainEnabled: saved || canContinue,
                onMain: { saved ? dismiss() : next() }
            )
        ) {
            Group {
                if saved {
                    review
                } else {
                    switch page {
                    case 0: editor($situation, placeholder: "My manager didn't reply to my message…")
                    case 1:
                        VStack(alignment: .leading, spacing: 10) {
                            editor($thought, placeholder: "They think my work isn't good enough…")
                            ScrollView(.horizontal) {
                                HStack(spacing: 8) {
                                    ForEach(Self.trapList) { trap in trapChip(trap) }
                                }
                            }
                            .scrollIndicators(.hidden)
                        }
                    case 2: belief($before)
                    case 3: editor($kinder, placeholder: "They're busy; no reply isn't a verdict on my work…")
                    default: belief($after)
                    }
                }
            }
            .padding(.top, 12)
            .id(saved ? 99 : page)
            .transition(.opacity)
        }
        .sensoryFeedback(.selection, trigger: page)
        .onAppear {
            wire(clock)
            clock.start()
        }
        .onDisappear { clock.stop() }
    }

    private func move(to value: Int) {
        withAnimation(.snappy) { page = value }
        if reduced { clock.jump(to: Double(value)) } else { clock.target = Double(value) }
    }

    private func back() {
        focused = false
        move(to: max(0, page - 1))
    }

    private func next() {
        focused = false
        if page < pages - 1 { move(to: page + 1); return }
        let note = [
            situation, thought, kinder,
            "Traps: " + traps.sorted().joined(separator: ", "),
            "Belief: \(Int(before))% → \(Int(after))%",
        ].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: "\n")
        context.insert(MindLog(kind: .journal, values: [before, after], tags: traps.sorted(), note: note))
        try? context.save()
        MindCache.refresh(in: context)
        withAnimation(.snappy) { saved = true }
        clock.target = Double(pages)
    }

    private func trapChip(_ trap: Trap) -> some View {
        let isOn = traps.contains(trap.name)
        return Button {
            withAnimation(.snappy) { if isOn { traps.remove(trap.name) } else { traps.insert(trap.name) } }
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(trap.name).font(Typography.caption).fontWeight(.bold)
                Text(trap.detail).font(Typography.caption).opacity(0.75)
            }
            .foregroundStyle(isOn ? MindStyle.deep : .white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(isOn ? Color.white : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(BreathPress(scale: 0.96))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func editor(_ text: Binding<String>, placeholder: String) -> some View {
        TextField("", text: text, prompt: Text(placeholder).foregroundStyle(.white.opacity(0.45)), axis: .vertical)
            .font(Typography.subtext)
            .lineLimit(2...5)
            .focused($focused)
            .tint(.white)
            .padding(16)
            .modifier(BreathGlass(shape: RoundedRectangle(cornerRadius: 22, style: .continuous)))
    }

    private func belief(_ value: Binding<Double>) -> some View {
        VStack(spacing: 8) {
            // The share, here now that there's no stage to show it.
            Text("\(Int(value.wrappedValue))%")
                .font(Typography.numeral(40))
                .monospacedDigit()
                .contentTransition(.numericText(value: value.wrappedValue))
                .animation(.snappy, value: value.wrappedValue)
                .frame(maxWidth: .infinity)
            Slider(value: value, in: 0...100, step: 5)
                .tint(blue)
            HStack {
                Text("Not at all")
                Spacer()
                Text("Completely")
            }
            .font(Typography.caption)
            .opacity(0.7)
        }
        .padding(16)
        .modifier(BreathGlass(shape: RoundedRectangle(cornerRadius: 22, style: .continuous)))
        .sensoryFeedback(.selection, trigger: value.wrappedValue)
    }

    private var review: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                card("The thought", thought, tint: Color.white.opacity(0.1))
                if !traps.isEmpty {
                    Text(traps.sorted().joined(separator: " · "))
                        .font(Typography.caption)
                        .fontWeight(.semibold)
                        .opacity(0.8)
                }
                card("A kinder way to see it", kinder, tint: MindStyle.accent.opacity(0.45))
            }
        }
        .scrollIndicators(.hidden)
        .frame(maxHeight: 200)
    }

    private func card(_ title: String, _ text: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(Typography.caption).fontWeight(.semibold).opacity(0.75)
            Text(text.trimmingCharacters(in: .whitespacesAndNewlines))
                .font(Typography.subtext)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

// MARK: - Wind down

/// A guided wind-down before sleep, one step at a time with the soft music: screens away, lights low,
/// park tomorrow's thoughts (written down and saved), then three slow 4·7·8 breaths on the shape and strip.
/// Ends with "Sleep well".
struct WindDownScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var clock = BreathClock()
    @State private var step = 0
    @State private var tomorrow = ""
    @State private var breathing = false
    @FocusState private var focused: Bool

    private struct Step { let title: String; let detail: String; let short: String }

    private let steps: [Step] = [
        Step(title: "Put screens away", detail: "Phone face down, out of reach if you can. The light and the scrolling keep your mind switched on.", short: "Screens"),
        Step(title: "Lights low, room cool", detail: "Dim the lights. A slightly cool room, around 18 to 20°C, helps you drift off.", short: "Lights"),
        Step(title: "Park tomorrow", detail: "Write down what's on your mind for tomorrow, so it doesn't have to stay in your head.", short: "Park"),
        Step(title: "Three slow breaths", detail: "In for 4, hold for 7, out for 8. Let your body get heavy.", short: "Breathe"),
    ]
    private let lilac = Color(hex: 0xC7B8F5)
    private let pattern = BreathPattern.relax
    private var track: StepTrack { StepTrack(steps: steps.map { StepTrack.Step(count: 1, word: $0.short) }) }

    var body: some View {
        let done = step >= steps.count
        let current = steps[min(step, steps.count - 1)]
        let t = clock.t
        let m = pattern.at(t)
        let breaths = min(3, m.cycle)
        BreathScreen(
            backdrop: CalmBackdrop(colors: [Color(hex: 0x14152E), Color(hex: 0x2A2558), Color(hex: 0x1C2C4A)], glow: lilac, glow2: Color(hex: 0x7FA8E8)),
            bar: BreathBar(title: "Wind down", short: done ? "Good night" : "\(step + 1) of \(steps.count)", onClose: { dismiss() }),
            stage: BreathStage(
                fill: lilac,
                level: breathing ? m.level : done ? 1 : track.level(clock.pos),
                echo: breathing ? pattern.at(t - 0.35).level : done ? 1 : track.level(clock.pos - 0.35),
                wall: clock.wall,
                progress: done ? 1 : (Double(step) + (step == 3 ? Double(breaths) / 3 : 0)) / Double(steps.count),
                still: reduced
            ) {
                VStack(spacing: 2) {
                    if done {
                        Text("Sleep well").font(Typography.button)
                        Image(systemName: "moon.zzz.fill").font(Typography.numeral(56))
                    } else if breathing {
                        Text(m.phase.word).font(Typography.subtext)
                        BreathCount(value: "\(Int(ceil(m.left)))")
                    } else {
                        Text(current.title).font(Typography.subtext).multilineTextAlignment(.center)
                        BreathCount(value: step == 3 ? "\(breaths)/3" : "\(step + 1)")
                    }
                }
                .accessibilityElement(children: .combine)
            },
            meta: done ? "If you're still awake after 20 minutes, get up, sit somewhere dim, and go back when you feel sleepy." : current.detail,
            strip: breathing
                ? BreathStrip(t: t, level: { pattern.at($0).level }, labels: pattern.labels(from: t - 6, to: t + 16), fill: lilac, pulse: clock.wall - clock.beatWall)
                : BreathStrip(t: clock.pos, level: { track.level($0) }, labels: track.labels, fill: lilac, pulse: clock.wall - clock.beatWall, px: 64),
            dock: BreathDock(
                options: [],
                selected: 0,
                status: done ? "Sleep well" : breathing ? "Breath \(min(breaths + 1, 3)) of 3" : "Step \(step + 1) of \(steps.count)",
                onSelect: { _ in },
                mainSymbol: done ? "moon.fill" : step == 3 ? (breaths >= 3 ? "checkmark" : breathing ? "wind" : "play.fill") : "checkmark",
                mainLabel: done ? "Good night" : step == 3 ? (breaths >= 3 ? "Finish" : "Start breathing")
                    : step == 2 && tomorrow.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Nothing to park" : "Done",
                mainEnabled: !(breathing && breaths < 3),
                onMain: { main(breaths: breaths) }
            )
        ) {
            if step == 2 {
                TextField("", text: $tomorrow, prompt: Text("Call the bank, finish the slides…").foregroundStyle(.white.opacity(0.45)), axis: .vertical)
                    .font(Typography.subtext)
                    .lineLimit(2...5)
                    .focused($focused)
                    .tint(.white)
                    .padding(16)
                    .modifier(BreathGlass(shape: RoundedRectangle(cornerRadius: 20, style: .continuous)))
                    .padding(.top, 12)
            }
        }
        .statusBarHidden(breathing)
        .sensoryFeedback(.selection, trigger: step)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.4), trigger: clock.beat)
        .onChange(of: breathing && breaths >= 3) { _, over in
            if over { breathing = false; clock.running = false }
        }
        .onAppear {
            clock.pattern = pattern
            wire(clock)
            clock.start()
            CalmSound.shared.play()
        }
        .onDisappear {
            clock.stop()
            CalmSound.shared.stop()
        }
    }

    private func main(breaths: Int) {
        if step >= steps.count { dismiss(); return }
        if step == 3 && breaths < 3 {
            clock.restartBreath()
            breathing = true
            clock.running = true
            return
        }
        focused = false
        if step == 2 {
            let text = tomorrow.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                context.insert(MindLog(kind: .journal, tags: ["Tomorrow"], note: "Tomorrow\n" + text))
                try? context.save()
                MindCache.refresh(in: context)
            }
        }
        withAnimation(.easeInOut(duration: 0.5)) { step += 1 }
        if reduced { clock.jump(to: Double(step)) } else { clock.target = Double(step) }
    }
}

// MARK: - Gratitude

/// Three good things, one at a time: the shape fills as each is written, the ring and strip step through
/// the three, the dock picks which one you're on. One entry a day; editing today's replaces it, and the
/// last few days are there to reread.
struct GratitudeScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Query(sort: \MindLog.day, order: .reverse) private var logs: [MindLog]
    @State private var clock = BreathClock()
    @State private var things = ["", "", ""]
    @State private var current = 0
    @State private var saved = false
    @State private var loaded = false
    @FocusState private var focused: Bool

    private let gold = Color(hex: 0xF2C46B)
    private let prompts = ["Someone who was kind, or helped", "Something you enjoyed, however small", "Something you did, or handled well"]
    private var track: StepTrack { StepTrack(steps: ["One", "Two", "Three"].map { StepTrack.Step(count: 1, word: $0) }) }

    private var entries: [MindLog] { logs.filter { $0.kind == .gratitude } }
    private var streak: Int { MindSummary(entries: logs.map(\.snapshot)).gratitudeStreak }
    private var filled: Int { things.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count }
    private var ready: Bool { filled == 3 }

    var body: some View {
        let here = things[current].trimmingCharacters(in: .whitespacesAndNewlines)
        let editButton: BreathBar.Action? = saved ? BreathBar.Action(symbol: "pencil", label: "Edit today's", action: { edit() }) : nil
        BreathScreen(
            backdrop: CalmBackdrop(colors: [Color(hex: 0x2B2240), Color(hex: 0x4A3A3A), Color(hex: 0x1F4F5C)], glow: gold, glow2: MindStyle.light),
            bar: BreathBar(title: "Three good things", short: streak > 1 ? "\(streak) days in a row" : "What went well today?", onClose: { dismiss() },
                           right: editButton),
            stage: BreathStage(fill: gold, level: Double(filled) / 3, echo: Double(filled) / 3, wall: clock.wall,
                               progress: Double(filled) / 3, still: reduced) {
                EmptyView()
            },
            // No stage here: just the words and today's three. The line says which one you're on (the
            // field's placeholder already asks the question).
            showsStage: false,
            meta: saved ? "Saved for today. Noticing good things trains your mind to find more of them." : "Good thing \(current + 1) of 3",
            strip: BreathStrip(t: clock.pos, level: { track.level($0) }, labels: track.labels, fill: gold, pulse: clock.wall - clock.beatWall, px: 80),
            dock: BreathDock(
                options: saved ? [] : ["1", "2", "3"].map { BreathDock.Option(label: $0) },
                selected: current,
                status: "Today's three",
                onSelect: { pick($0) },
                mainSymbol: saved ? "checkmark" : current < 2 ? "arrow.right" : "checkmark",
                mainLabel: saved ? "Done" : current < 2 ? "Next" : "Save",
                mainEnabled: saved || (current < 2 ? !here.isEmpty : ready),
                onMain: { saved ? dismiss() : current < 2 ? pick(current + 1) : save() }
            )
        ) {
            Group {
                if saved {
                    savedList
                } else {
                    TextField("", text: $things[current], prompt: Text(prompts[current]).foregroundStyle(.white.opacity(0.45)), axis: .vertical)
                        .font(Typography.subtext)
                        .lineLimit(1...4)
                        .focused($focused)
                        .submitLabel(current < 2 ? .next : .done)
                        .onSubmit { if current < 2 { pick(current + 1) } else if ready { save() } }
                        .tint(gold)
                        .padding(16)
                        .modifier(BreathGlass(shape: RoundedRectangle(cornerRadius: 20, style: .continuous)))
                        .id(current)
                }
            }
            .padding(.top, 12)
        }
        .sensoryFeedback(.success, trigger: saved)
        .onAppear {
            wire(clock)
            clock.start()
            guard !loaded else { return }
            loaded = true
            if let today = entries.first(where: { Calendar.current.isDateInToday($0.day) }) {
                let lines = today.note.components(separatedBy: "\n")
                things = (0..<3).map { $0 < lines.count ? lines[$0] : "" }
                saved = true
                clock.jump(to: 3)
            }
        }
        .onDisappear { clock.stop() }
    }

    private var savedList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(things.enumerated()), id: \.offset) { _, thing in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "sparkle").foregroundStyle(gold).padding(.top, 2)
                        Text(thing).font(Typography.subtext).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .modifier(BreathGlass(shape: RoundedRectangle(cornerRadius: 16, style: .continuous)))
                }
                let earlier = entries.filter { !Calendar.current.isDateInToday($0.day) }.prefix(5)
                if !earlier.isEmpty {
                    Text("Earlier").font(Typography.caption).fontWeight(.semibold).opacity(0.7).padding(.top, 6)
                    ForEach(Array(earlier)) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
                                .font(Typography.caption)
                                .foregroundStyle(gold)
                            Text(entry.note.split(separator: "\n").joined(separator: " · "))
                                .font(Typography.caption)
                                .opacity(0.85)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .frame(maxHeight: 220)
    }

    private func pick(_ index: Int) {
        withAnimation(.snappy) { current = index }
        if reduced { clock.jump(to: Double(index)) } else { clock.target = Double(index) }
        focused = true
    }

    private func edit() {
        withAnimation(.snappy) { saved = false; current = 0 }
        clock.target = 0
    }

    private func save() {
        focused = false
        for log in entries where Calendar.current.isDateInToday(log.day) { context.delete(log) }
        context.insert(MindLog(kind: .gratitude, note: things.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: "\n")))
        try? context.save()
        MindCache.refresh(in: context)
        withAnimation(.snappy) { saved = true }
        clock.target = 3
    }
}

// MARK: - Mood boosters

/// Your own list of small things that help. The shape breathes evenly (5·5) while you look; the white
/// button picks one at random to do (logged when you tap Done), and you can add your own or from ideas.
struct BoostersScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage(MoodBoosters.key) private var json = "[]"
    @State private var clock = BreathClock()
    @State private var draft = ""
    @State private var pick: String?
    @FocusState private var typing: Bool

    private let warm = Color(hex: 0xF5A97F)
    private let pattern = BreathPattern.even
    private var list: [String] { MoodBoosters.decode(json) }

    var body: some View {
        let t = clock.t
        let m = pattern.at(t)
        BreathScreen(
            backdrop: CalmBackdrop(colors: [Color(hex: 0x2E2440), Color(hex: 0x5A3A44), Color(hex: 0x2E3F66)], glow: warm, glow2: Color(hex: 0xC7B8F5)),
            bar: BreathBar(title: "Mood boosters", short: "\(list.count) on your list", onClose: { dismiss() }),
            stage: BreathStage(fill: warm, level: m.level, echo: pattern.at(t - 0.35).level, wall: clock.wall,
                               progress: list.isEmpty ? 0 : min(1, Double(list.count) / Double(list.count + MoodBoosters.ideas.filter { !list.contains($0) }.count)),
                               still: reduced) {
                EmptyView()
            },
            // No stage here: just the words and your list.
            showsStage: false,
            meta: pick.map { "Try this now: \($0)" } ?? "Small things that help you feel a bit better. On a low day, Mind suggests one.",
            strip: BreathStrip(t: t, level: { pattern.at($0).level }, labels: pattern.labels(from: t - 6, to: t + 16), fill: warm, pulse: clock.wall - clock.beatWall),
            dock: BreathDock(
                options: [],
                selected: 0,
                status: pick == nil ? "Try one now" : "Or try another",
                onSelect: { _ in },
                mainSymbol: "sparkles",
                mainLabel: pick == nil ? "Try one now" : "Another",
                mainEnabled: !list.isEmpty,
                onMain: { shuffle() }
            )
        ) {
            VStack(alignment: .leading, spacing: 10) {
                if let pick {
                    AsyncButton(label: "Done", leadingSymbol: "checkmark", tone: .white, ink: MindStyle.deep, stretches: true, instant: true, showsLine: false, compact: true) {
                        context.insert(MindLog(kind: .booster, note: pick))
                        try? context.save()
                        MindCache.refresh(in: context)
                        withAnimation(.snappy) { self.pick = nil }
                    }
                    .transition(.opacity)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(list, id: \.self) { item in
                            HStack(spacing: 10) {
                                Image(systemName: "heart.fill").foregroundStyle(warm)
                                Text(item).font(Typography.subtext).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 6)
                                Button {
                                    withAnimation(.snappy) { json = MoodBoosters.encode(list.filter { $0 != item }) }
                                } label: {
                                    Image(systemName: "minus.circle.fill").font(Typography.subtext).opacity(0.6)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove \(item)")
                            }
                            .padding(12)
                            .modifier(BreathGlass(shape: RoundedRectangle(cornerRadius: 16, style: .continuous)))
                        }
                        HStack(spacing: 8) {
                            TextField("", text: $draft, prompt: Text("Add your own").foregroundStyle(.white.opacity(0.45)))
                                .font(Typography.subtext)
                                .focused($typing)
                                .submitLabel(.done)
                                .onSubmit(add)
                                .tint(warm)
                                .padding(12)
                                .modifier(BreathGlass(shape: RoundedRectangle(cornerRadius: 16, style: .continuous)))
                            Button(action: add) {
                                Image(systemName: "plus")
                                    .font(Typography.subtext)
                                    .foregroundStyle(MindStyle.deep)
                                    .frame(width: 44, height: 44)
                                    .background(Color.white, in: Circle())
                            }
                            .buttonStyle(BreathPress(scale: 0.92))
                            .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                            .accessibilityLabel("Add")
                        }
                        let ideas = MoodBoosters.ideas.filter { !list.contains($0) }
                        if !ideas.isEmpty {
                            FlowLayout(spacing: 8) {
                                ForEach(ideas, id: \.self) { idea in
                                    Button {
                                        withAnimation(.snappy) { json = MoodBoosters.encode(list + [idea]) }
                                    } label: {
                                        Label(idea, systemImage: "plus")
                                            .font(Typography.caption)
                                            .fontWeight(.semibold)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .background(Color.white.opacity(0.1), in: Capsule())
                                    }
                                    .buttonStyle(BreathPress(scale: 0.96))
                                }
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
            }
            .padding(.top, 12)
        }
        .sensoryFeedback(.selection, trigger: pick)
        .onAppear {
            clock.pattern = pattern
            clock.running = true
            clock.start()
        }
        .onDisappear { clock.stop() }
    }

    private func add() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !list.contains(text) else { return }
        withAnimation(.snappy) { json = MoodBoosters.encode(list + [text]) }
        draft = ""
    }

    private func shuffle() {
        let options = list.filter { $0 != pick }
        withAnimation(.snappy) { pick = options.randomElement() ?? list.first }
    }
}
