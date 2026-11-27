import Inject
import SwiftData
import SwiftUI

/// Daily Metrics opens on four full-screen stories (Playground): last night's
/// sleep, heart, moving and medicines, plus a fifth after sleep while
/// Women-friendly or Men-friendly is on. Each says one thing in a big number.
/// They're laid out and move like Construct Design's "onboard" pager: drag them
/// sideways, the art slides slower than the words, the ground blends from one
/// story's colours to the next, and the bars at the bottom fill on their own
/// until you touch it. One black pill: "Continue", then "See the details" on the
/// last story. See DESIGN.md › Stories.
struct StoriesView: View {
    var onDetails: () -> Void = {}

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query private var medications: [Medication]
    /// Redraws the women's story when a body log is saved.
    @AppStorage(CycleCache.versionKey) private var cycleVersion = 0
    @AppStorage(MensCache.versionKey) private var mensVersion = 0

    var body: some View {
        // The pager keeps the drag to itself, so the stories aren't rebuilt every frame.
        // Read here, where the safe area still counts: the pager itself runs edge to edge.
        GeometryReader { safe in
            StoryPager(stories: makeStories(), insets: safe.safeAreaInsets, onDetails: onDetails, onBack: { dismiss() })
        }
            .toolbar(.hidden, for: .navigationBar)
            .preferredColorScheme(.light)
            .enableInjection()
    }

    // MARK: Stories

    fileprivate struct Story {
        let eyebrow: String
        let statement: String
        let line: String
        let colors: [Color]
        let art: AnyView
        /// The art takes touches (the award seal on the women's and men's stories).
        var interactive = false
    }

    private func makeStories() -> [Story] {
        let days = HealthProfileEngine.days(count: 7, notes: notes, medications: medications)
        let sleep = MetricsSample.sleep
        let usual = Int((HealthProfileEngine.average(days.dropLast().map(\.sleepHours)) * 60).rounded())
        let delta = sleep.totalMinutes - usual
        let sleepLine = "\(Int((sleep.achieved * 100).rounded()))% of your goal, and "
            + (abs(delta) < 5 ? "about the same as usual." : "\(formatDuration(minutes: abs(delta))) \(delta > 0 ? "more" : "less") than usual.")

        let resting = days.map(\.restingHeartRate)
        let restingNow = Int((resting.last ?? 60).rounded())
        let spread = Int(((resting.max() ?? 0) - (resting.min() ?? 0)).rounded())
        let heartLine = spread <= 3
            ? "Resting heart rate held within \(spread) bpm all week. Nice and calm."
            : "Resting heart rate moved \(spread) bpm this week. Sleep and stress both nudge it."

        let goal = Int(HealthProfileEngine.stepGoal)
        let steps = Int(days.last?.steps ?? 0)
        let left = max(goal - steps, 0)
        let moveLine = left == 0
            ? "You hit your \(goal.formatted()) today. That's the goal done."
            : "\(left.formatted()) to go for your \(goal.formatted()). A \(max(5, Int((Double(left) / 100 / 5).rounded()) * 5))-minute walk gets you there."

        let due = medications.filter { $0.schedule != .asNeeded && $0.isDue(on: .now) }
        let doses = due.flatMap { medication in medication.times.map { (medication, $0) } }.sorted { $0.1 < $1.1 }
        let taken = doses.filter { $0.0.log(at: $0.1, on: .now)?.takenAt != nil }
        let next = doses.first { $0.0.log(at: $0.1, on: .now) == nil }
        let medsStatement = doses.isEmpty ? "No doses\ntoday" : "\(taken.count) of \(doses.count)\ndoses"
        let medsLine: String
        if medications.isEmpty {
            medsLine = "Add your medicines and VeyaWell will remind you when they're due."
        } else if let next {
            medsLine = "\(next.0.name) at \(MedicationText.time(next.1)) is \(doses.count - taken.count == 1 ? "the last one" : "next") today."
        } else {
            medsLine = doses.isEmpty ? "Nothing scheduled for today." : "All done for today. Nicely kept."
        }

        var stories = [
            Story(
                eyebrow: "Last night",
                statement: "You slept\n\(formatDuration(minutes: sleep.totalMinutes))",
                line: sleepLine,
                colors: [Color(hex: 0x5B7BD6), Theme.Metric.purple],
                art: AnyView(Image("MetricsSleep").resizable().scaledToFit().frame(height: 300))
            ),
            Story(
                eyebrow: "Your heart",
                statement: "Steady at\n\(restingNow) bpm",
                line: heartLine,
                colors: [Color(hex: 0xE86A6A), Theme.Card.labs],
                art: AnyView(LottieArt("Vitals").frame(height: 306))
            ),
            Story(
                eyebrow: "Moving",
                statement: "\(steps.formatted())\nsteps",
                line: moveLine,
                colors: [Theme.Metric.orange, Theme.Metric.yellow],
                art: AnyView(LottieArt("Cycling").frame(height: 318))
            ),
            Story(
                eyebrow: "Medicines",
                statement: medsStatement,
                line: medsLine,
                colors: [Theme.Metric.sleep, Color(hex: 0xC1D88E)],
                art: AnyView(LottieArt("Medicine").frame(height: 260))
            ),
        ]
        if var him = mensStory() {
            him.interactive = true
            stories.insert(him, at: 1)
        }
        if var her = womensStory() {
            her.interactive = true
            stories.insert(her, at: 1)
        }
        return stories
    }

    /// Women-friendly: one story for where she is now, after sleep. Nil when the
    /// switch is off or the life stage is "none of these". See DESIGN.md › Women-friendly.
    private func womensStory() -> Story? {
        let person = UserProfile.current
        guard person.womensHealthEnabled else { return nil }
        let cycle = CycleCache.summary
        let rose = [CyclePhase.menstrual.color, Color(hex: 0xF4A7B9)]
        func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated)) }

        switch person.stage ?? .periods {
        case .pregnant:
            guard let due = person.details.dueDate, let progress = PregnancyGuide.progress(due: due) else {
                return Story(eyebrow: "Your pregnancy", statement: "Add your\ndue date", line: "Add it in Women's Health to see your week, your baby's size and the visits coming up.", colors: rose, art: AnyView(HerStoryArt(progress: 0, number: nil, caption: nil, symbol: "figure.stand.dress", color: rose[0])))
            }
            let left = max(0, 40 - progress.week)
            let size = PregnancyGuide.size(week: progress.week).map { "Your baby's about the size of \($0). " } ?? ""
            return Story(
                eyebrow: "Your pregnancy · trimester \(progress.trimester)",
                statement: "Week \(progress.week)\nof 40",
                line: size + "Due \(day(due)), \(left) week\(left == 1 ? "" : "s") to go.",
                colors: rose,
                art: AnyView(HerStoryArt(progress: Double(progress.week) / 40, number: "\(progress.week)", caption: "weeks", symbol: nil, color: rose[0]))
            )

        case .postpartum:
            let weeks = person.weeksPostpartum ?? 0
            return Story(
                eyebrow: "After your baby",
                statement: person.weeksPostpartum == nil ? "Add your\nbaby's birth date" : "Week \(weeks)\nafter birth",
                line: weeks < 6
                    ? "Rest when you can. Your 6-week check is a good time to ask about recovery, mood and contraception."
                    : "Walks and a few pelvic floor sets a day help you get strong again. Go at your own pace.",
                colors: rose,
                art: AnyView(HerStoryArt(progress: min(Double(weeks) / 12, 1), number: person.weeksPostpartum.map { "\($0)" }, caption: "weeks", symbol: "figure.and.child.holdinghands", color: rose[0]))
            )

        case .menopause:
            let since = Calendar.current.date(byAdding: .day, value: -30, to: .now) ?? .now
            let recent = CycleCache.days.filter { $0.day >= since }
            let flushes = recent.filter { $0.symptoms.contains(.hotFlush) || $0.symptoms.contains(.nightSweats) }.count
            let lilac = [CyclePhase.luteal.color, Color(hex: 0xC9BFF3)]
            return Story(
                eyebrow: "This month",
                statement: recent.isEmpty ? "How are\nyou feeling?" : (flushes == 0 ? "A calm\nmonth" : "\(flushes) day\(flushes == 1 ? "" : "s") of\nhot flushes"),
                line: recent.isEmpty
                    ? "Log hot flushes, night sweats and sleep in Women's Health to see your month here."
                    : "A cool bedroom, less caffeine and alcohol, and strength work for your bones all help.",
                colors: lilac,
                art: AnyView(HerStoryArt(progress: recent.isEmpty ? 0 : Double(flushes) / 30, number: recent.isEmpty ? nil : "\(flushes)", caption: recent.isEmpty ? nil : "of 30 days", symbol: "thermometer.sun.fill", color: lilac[0]))
            )

        case .notApplicable:
            return nil

        case .periods, .trying, .perimenopause:
            guard cycle.hasData, let cycleDay = cycle.cycleDay, let phase = cycle.phase else {
                return Story(eyebrow: "Your cycle", statement: "Log your\nperiod", line: "Log it in Women's Health to see your cycle day, phase and next period here.", colors: rose, art: AnyView(HerStoryArt(progress: 0, number: nil, caption: nil, symbol: "drop.fill", color: rose[0])))
            }
            let statement: String
            if cycle.lateBy > 0 {
                statement = "Period\n\(cycle.lateBy) day\(cycle.lateBy == 1 ? "" : "s") late"
            } else if phase == .menstrual {
                statement = "Period\nday \(cycleDay)"
            } else {
                statement = "Day \(cycleDay)\n\(phase.title)"
            }
            var line = phase.message
            if cycle.lateBy == 0, let next = cycle.nextStart, phase != .menstrual {
                let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now), to: next).day ?? 0
                line += days <= 1 ? " Your period may start tomorrow." : " Next period in about \(days) days."
            }
            if person.stage == .trying, let fertile = cycle.fertile {
                line += fertile.contains(Calendar.current.startOfDay(for: .now)) ? " You're in your fertile window." : " Fertile window from \(day(fertile.lowerBound))."
            }
            return Story(
                eyebrow: "Your cycle",
                statement: statement,
                line: line,
                colors: Self.phaseColors(phase),
                art: AnyView(
                    CycleWheel(cycle: cycle, line: 20)
                        .frame(width: 220, height: 220)
                        .overlay {
                            VStack(spacing: 0) {
                                Text("\(cycleDay)")
                                    .font(Typography.numeral(56))
                                    .foregroundStyle(phase.color)
                                Text("day")
                                    .font(Typography.subtext)
                                    .foregroundStyle(Theme.subtle)
                            }
                        }
                        .padding(18)
                        .background(Color.white, in: Circle())
                        .chunky()
                        .padding(.bottom, 20)
                )
            )
        }
    }

    /// Men-friendly: one story after sleep, most pressing first: a high blood
    /// pressure reading, a screening due, the latest reading, or a nudge to log one.
    private func mensStory() -> Story? {
        let person = UserProfile.current
        guard person.mensHealthEnabled else { return nil }
        let summary = MensCache.summary
        let blue = [MenStyle.deep, MenStyle.light]
        let due = MenScreening.applying(to: person).filter { $0.due }
        if let latest = summary.latest, latest.systolic >= 140 || latest.diastolic >= 90 {
            return Story(
                eyebrow: "Your heart",
                statement: "\(latest.systolic)/\(latest.diastolic)\nlast time",
                line: "That's high. Measure again on a few mornings this week, and show your doctor the readings.",
                colors: [Color(hex: 0xC2562F), Color(hex: 0xEE9A6B)],
                art: AnyView(HerStoryArt(progress: min(Double(latest.systolic - 90) / 90, 1), number: "\(latest.systolic)", caption: "over \(latest.diastolic)", symbol: nil, color: Theme.Metric.orange))
            )
        }
        if !due.isEmpty {
            return Story(
                eyebrow: "Men's health",
                statement: due.count == 1 ? "1 screening\ndue" : "\(due.count) screenings\ndue",
                line: due.prefix(2).map { $0.screening.title }.joined(separator: " and ") + ". Mark them done in Men's Health.",
                colors: blue,
                art: AnyView(HerStoryArt(progress: 0, number: "\(due.count)", caption: "due", symbol: nil, color: MenStyle.accent))
            )
        }
        if let latest = summary.latest {
            let band = MensSummary.band(latest.systolic, latest.diastolic)
            return Story(
                eyebrow: "Your heart",
                statement: "\(latest.systolic)/\(latest.diastolic)\n\(band.title.lowercased())",
                line: summary.average.map { "Your 14-day average is \($0.systolic)/\($0.diastolic). Keep checking now and then." } ?? "Keep checking now and then: a few readings tell more than one.",
                colors: blue,
                art: AnyView(HerStoryArt(progress: min(Double(latest.systolic - 90) / 90, 1), number: "\(latest.systolic)", caption: "over \(latest.diastolic)", symbol: nil, color: MenStyle.accent))
            )
        }
        return Story(
            eyebrow: "Your heart",
            statement: "Log your\nblood pressure",
            line: "Men's blood pressure tends to rise earlier. One reading from a home monitor or the pharmacy starts your record.",
            colors: blue,
            art: AnyView(HerStoryArt(progress: 0, number: nil, caption: nil, symbol: "heart.fill", color: MenStyle.accent))
        )
    }

    /// Each phase's colour, deeper at the top, so white text reads on both ends.
    private static func phaseColors(_ phase: CyclePhase) -> [Color] {
        switch phase {
        case .menstrual: [Color(hex: 0xE76F8A), Color(hex: 0xF4A7B9)]
        case .follicular: [Color(hex: 0x3F9A6E), Color(hex: 0x8CCBA8)]
        case .ovulation: [Color(hex: 0xD98C1F), Color(hex: 0xEDBE6A)]
        case .luteal: [Color(hex: 0x7C6AD6), Color(hex: 0xB9ADF0)]
        }
    }
}

// MARK: - The pager

/// Construct Design's "onboard" pager, holding VeyaWell's stories. Its motion is tuned by
/// hand: leave the physics. Sizes are the reference's 393 × 852 screen, scaled by height.
private struct StoryPager: View {
    let stories: [StoriesView.Story]
    let insets: EdgeInsets
    let onDetails: () -> Void
    let onBack: () -> Void

    init(stories: [StoriesView.Story], insets: EdgeInsets, onDetails: @escaping () -> Void, onBack: @escaping () -> Void) {
        self.stories = stories
        self.insets = insets
        self.onDetails = onDetails
        self.onBack = onBack
    }

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var page = 0
    /// Points, while the finger is down.
    @State private var drag: CGFloat = 0
    @State private var dragging = false
    @State private var downAt: Date?
    /// Plays a page every 3.4 s until the first touch.
    @State private var auto = true
    /// Bumped on each page a person lands on, for the haptic.
    @State private var landed = 0

    /// A page every 3.4 s; the current bar fills over the same time.
    static let interval = 3.4
    /// The reference's spring, cubic-bezier(.32, 1.2, .42, 1).
    static func spring(_ duration: Double) -> Animation { .timingCurve(0.32, 1.2, 0.42, 1, duration: duration) }
    private var count: Int { stories.count }
    private var last: Int { stories.count - 1 }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let k = h / 852
            ZStack(alignment: .topLeading) {
                ground(w: w)
                pager(w: w, h: h, k: k)
                // Where the old top bar's row sat: 12 pt under the status bar.
                top
                    .padding(.top, insets.top + 12)
                // The pill where the old buttons sat: 8 pt above the home indicator.
                footer
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.horizontal, 20)
                    .padding(.bottom, insets.bottom + 8)
            }
            .frame(width: w, height: h)
        }
        .ignoresSafeArea()
        .sensoryFeedback(.selection, trigger: landed)
        .task(id: "\(page)-\(auto)") { await advance() }
        .onAppear { if reduced { auto = false } }
    }

    // MARK: Ground

    /// The ground blends from this story's colours to the neighbour's as you drag.
    private func ground(w: CGFloat) -> some View {
        let pos = Double(page) - Double(drag / max(1, w))
        let lo = Int(min(max(0, pos.rounded(.down)), Double(last)))
        let hi = min(last, lo + 1)
        let f = min(max(0, pos - Double(lo)), 1)
        let a = stories[lo].colors, b = stories[hi].colors
        let top = a.first!.mix(with: b.first!, by: f, in: .perceptual)
        let bottom = a.last!.mix(with: b.last!, by: f, in: .perceptual)
        return LinearGradient(colors: [top, bottom], startPoint: UnitPoint(x: 0.4, y: 0), endPoint: UnitPoint(x: 0.6, y: 1))
            .animation(dragging ? nil : .easeInOut(duration: 0.5), value: pos)
    }

    // MARK: Pages

    private func pager(w: CGFloat, h: CGFloat, k: CGFloat) -> some View {
        let pos = Double(page) - Double(drag / max(1, w))
        return ZStack(alignment: .topLeading) {
            ForEach(stories.indices.filter { abs(Double($0) - pos) < 1.6 }, id: \.self) { i in
                let off = CGFloat(i - page) * w + drag
                ZStack(alignment: .topLeading) {
                    // The art, 433 × 430 from y 40, its top and bottom dissolving into the ground,
                    // sliding at 0.58 × the page (parallax).
                    stories[i].art
                        .scaleEffect(min(1, k))
                        .frame(width: w + 40, height: 430 * k)
                        .mask {
                            LinearGradient(stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .black, location: 70 / 430),
                                .init(color: .black, location: 0.8),
                                .init(color: .clear, location: 1),
                            ], startPoint: .top, endPoint: .bottom)
                        }
                        .offset(x: -20 - off * 0.42, y: 40 * k)
                        // The seal's words: the story's eyebrow and its statement.
                        .environment(\.sealWords, [stories[i].eyebrow, stories[i].statement.replacingOccurrences(of: "\n", with: " ")])
                        .allowsHitTesting(stories[i].interactive && i == page)
                        .accessibilityHidden(!stories[i].interactive)

                    copy(i)
                        .frame(width: w - 48, alignment: .leading)
                        // A little lower than the reference's 466, closer to the bars.
                        .offset(x: 24, y: 506 * k)
                }
                .frame(width: w, height: h, alignment: .topLeading)
                .clipped()
                .offset(x: off)
            }
        }
        .frame(width: w, height: h, alignment: .topLeading)
        .contentShape(Rectangle())
        // Simultaneous, so the award seal on a story can still be pressed while the pages swipe.
        .simultaneousGesture(swipe)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(a11y)
        .accessibilityHint("Swipe up or down for the next or previous story.")
        .accessibilityAdjustableAction { direction in
            auto = false
            switch direction {
            case .increment: go(page + 1)
            case .decrement: go(page - 1)
            @unknown default: break
            }
        }
    }

    private var a11y: String {
        let story = stories[min(page, last)]
        return "\(story.eyebrow). \(story.statement.replacingOccurrences(of: "\n", with: " ")). \(story.line). Story \(page + 1) of \(count)."
    }

    /// The label, the statement and the line; the arriving page's rise 14 pt, 60 and 120 ms apart.
    private func copy(_ i: Int) -> some View {
        let story = stories[i]
        let on = i == page
        return VStack(alignment: .leading, spacing: 0) {
            Text(story.eyebrow)
                .font(Typography.subtext)
                .opacity(0.72)
                .rise(on, delay: 0, reduced: reduced)
            Text(story.statement)
                .font(Typography.numeral(40))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
                .rise(on, delay: 0.06, reduced: reduced)
            Text(story.line)
                .font(Typography.subtext)
                .fontWeight(.medium)
                .lineSpacing(4)
                .opacity(0.82)
                .frame(maxWidth: 330, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
                .rise(on, delay: 0.12, reduced: reduced)
        }
        .foregroundStyle(.white)
    }

    // MARK: Drag

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if !dragging {
                    dragging = true
                    auto = false
                    downAt = value.time
                }
                var dx = value.translation.width
                // Rubber band at the ends.
                if (page == 0 && dx > 0) || (page == last && dx < 0) { dx *= 0.3 }
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) { drag = dx }
            }
            .onEnded { value in
                let dx = value.translation.width
                let ms = max(1, value.time.timeIntervalSince(downAt ?? value.time) * 1000)
                let speed = dx / ms
                dragging = false
                downAt = nil
                if dx < -70 || speed < -0.45 {
                    go(page + 1)
                } else if dx > 70 || speed > 0.45 {
                    go(page - 1)
                } else {
                    withAnimation(reduced ? nil : Self.spring(0.62)) { drag = 0 }
                }
            }
    }

    /// A person moved the page: the soft click a step higher per page, and a selection tick.
    private func go(_ index: Int) {
        let next = min(max(0, index), last)
        BoardSound.storyPage(next)
        landed += 1
        withAnimation(reduced ? nil : Self.spring(0.62)) {
            page = next
            drag = 0
        }
    }

    /// Autoplay: on to the next story after 3.4 s, quietly. Stops on the last.
    private func advance() async {
        guard auto, !reduced, page < last else { return }
        try? await Task.sleep(for: .seconds(Self.interval))
        guard !Task.isCancelled, auto, !dragging else { return }
        withAnimation(Self.spring(0.62)) { page += 1 }
    }

    // MARK: Top row

    private var top: some View {
        HStack {
            Button(action: onBack) {
                Image(systemName: "arrow.left")
                    .font(Typography.button)
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            Spacer()
            Text("\(page + 1) of \(count)")
                .font(Typography.subtext)
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.snappy, value: page)
                .opacity(0.82)
        }
        .foregroundStyle(.white)
        .frame(height: 44)
        .padding(.leading, 20)
        .padding(.trailing, 22)
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(0..<count, id: \.self) { i in
                    StoryBar(state: i < page ? .done : (i == page ? (auto && !reduced ? .run : .done) : .todo))
                        .id("\(i)-\(page)-\(auto)")
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 18)
            .accessibilityHidden(true)

            HStack(spacing: 10) {
            Button {
                auto = false
                if page < last {
                    go(page + 1)
                } else {
                    BoardSound.play(.storyDone)
                    onDetails()
                }
            } label: {
                let label = page < last ? "Continue" : "See the details"
                ZStack {
                    // The label swaps in from 60 % below.
                    Text(label)
                        .id(label)
                        .transition(.asymmetric(insertion: .offset(y: 35).combined(with: .opacity), removal: .identity))
                }
                .animation(reduced ? nil : Self.spring(0.45), value: label)
                .font(Typography.button)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 58)
                .clipShape(Capsule())
                .background(Theme.ink, in: Capsule())
                .overlay {
                    // A faint top highlight.
                    Capsule()
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.12), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.28), radius: 12, y: 12)
            }
            .buttonStyle(PillPress())

            // Straight to the overview, from any story.
            Button {
                auto = false
                BoardSound.play(.storyDone)
                onDetails()
            } label: {
                Image(systemName: "arrow.right")
                    .font(Typography.button)
                    .foregroundStyle(Theme.ink)
                    .frame(width: 58, height: 58)
                    .background(.white.opacity(0.95), in: Circle())
                    .shadow(color: .black.opacity(0.18), radius: 12, y: 12)
            }
            .buttonStyle(PillPress())
            .accessibilityLabel("Go to the overview")
            }

        }
    }
}

/// One story bar: 3 pt, the ground's ink at 26 % with an ink fill.
private struct StoryBar: View {
    enum Phase { case todo, run, done }
    let state: Phase

    init(state: Phase) {
        self.state = state
    }

    @State private var fill: CGFloat = 0

    var body: some View {
        RoundedRectangle(cornerRadius: 1.5)
            .fill(.white.opacity(0.26))
            .overlay {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(.white)
                    .scaleEffect(x: state == .done ? 1 : fill, y: 1, anchor: .leading)
            }
            .clipShape(RoundedRectangle(cornerRadius: 1.5))
            .frame(height: 3)
            .onAppear {
                guard state == .run else { return }
                withAnimation(.linear(duration: StoryPager.interval)) { fill = 1 }
            }
    }
}

/// The pill presses to 97 % on the reference's spring.
private struct PillPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(StoryPager.spring(0.3), value: configuration.isPressed)
    }
}

private extension View {
    /// The arriving page's copy rises 14 pt on the spring (0.7 s) and fades in (0.5 s), after `delay`.
    func rise(_ on: Bool, delay: Double, reduced: Bool) -> some View {
        offset(y: on || reduced ? 0 : 14)
            .animation(reduced ? nil : StoryPager.spring(0.7).delay(on ? delay : 0), value: on)
            .opacity(on ? 1 : 0)
            .animation(reduced ? nil : .easeInOut(duration: 0.5).delay(on ? delay : 0), value: on)
    }
}

/// The women's and men's story art: the award seal (Construct Design · award-seal) in pale line work on the
/// story's gradient, the story's eyebrow and statement set round it, turning slowly; press it and it takes
/// a fast, ticking turn. (The numbers it used to show are in the statement beside it.)
private struct HerStoryArt: View {
    let progress: Double
    let number: String?
    let caption: String?
    let symbol: String?
    let color: Color

    @Environment(\.sealWords) private var words

    var body: some View {
        AwardSeal(
            text: words.isEmpty ? [[number, caption].compactMap { $0 }.joined(separator: " "), "VeyaWell"] : words,
            size: 250,
            tone: Color(hex: 0xEEF3F9)
        )
        .padding(.bottom, 20)
    }
}

extension EnvironmentValues {
    /// The words the story art's award seal sets round its circle.
    @Entry var sealWords: [String] = []
}

extension View {
    /// Playground's chunky press: a hard 4pt shadow under the button. The view
    /// is flattened first, so only its outline casts the shadow, not the text
    /// or icon on it.
    func chunky() -> some View {
        compositingGroup()
            .shadow(color: Theme.ink.opacity(0.14), radius: 0, y: 4)
    }
}

#Preview {
    StoriesView()
        .modelContainer(for: [SymptomNote.self, Medication.self, DoseLog.self], inMemory: true)
}
