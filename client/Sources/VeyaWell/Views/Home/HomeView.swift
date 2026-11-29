import Inject
import SwiftData
import SwiftUI

/// Home (Daylight): a greeting under the evening sky, Today (a carousel of what's
/// left to do: doses, the workout, challenge and goal check-ins, profile alerts),
/// and the four health areas as depth cards with a live line each. See DESIGN.md › Home.
struct HomeView: View {
    enum Section: Hashable { case dailyMetrics, labReports, symptomRegistry, prescriptions, medications, challenges }

    var name = "there"
    var gender: Gender = .male
    var onOpen: (Section) -> Void = { _ in }
    var onOpenChallenge: (PersonalChallenge) -> Void = { _ in }
    /// The My Health button under the greeting.
    var onProfile: () -> Void = {}
    var onOpenWorkout: (String, Date) -> Void = { _, _ in }
    var onOpenHealthProfile: () -> Void = {}
    var onOpenToday: () -> Void = {}
    /// The Today button: opens the day's cards on their own screen.
    var onOpenTodayCards: () -> Void = {}
    var onOpenGoals: () -> Void = {}
    var onOpenWomensHealth: () -> Void = {}
    var onOpenMensHealth: () -> Void = {}
    var onOpenHistory: () -> Void = {}
    var onOpenWater: () -> Void = {}

    @ObserveInjection private var inject
    @Environment(\.openMind) private var openMind
    /// The My Health card's own night (Drift), drifting by itself.
    @State private var cardNight = DriftMotion()
    /// My Fitness's sky in the stack: the mirror of My Health's, deep night while My Health's is near
    /// sunrise and the other way round, held there as My Health's drifts.
    @State private var fitnessSky = DriftMotion()
    @Environment(\.openProfile) private var openProfile
    @Environment(\.openCare) private var openCare
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query private var medications: [Medication]
    @Query(sort: \MedicalDocument.createdAt, order: .reverse) private var documents: [MedicalDocument]
    @Query(sort: \PersonalChallenge.createdAt, order: .reverse) private var challenges: [PersonalChallenge]
    @Query(sort: \PersonalGoal.createdAt) private var goals: [PersonalGoal]
    @Query(sort: \WorkoutPlan.createdAt, order: .reverse) private var plans: [WorkoutPlan]
    @Query private var doseLogs: [DoseLog]
    @Query private var goalLogs: [GoalLog]
    @Query private var workoutLogs: [WorkoutLog]
    @Query private var challengeLogs: [ChallengeLog]
    @Query(sort: \FoodEntry.day) private var foods: [FoodEntry]
    /// Which side My Health opens on (`MyHealthView`'s switch), set by the card that was tapped.
    @AppStorage("myHealth.mode") private var healthMode = "health"
    @State private var appeared = false
    private let profileWatch = ProfileWatch()
    @State private var updatedAt = Date.now
    /// A health card is being held and moved, so the page stays still under it.
    @State private var boardHolding = false

    private let margin: CGFloat = 24

    var body: some View {
        let days = HealthProfileEngine.days(count: 28, notes: notes, medications: medications)
        // The Health Profile score: built only from cross-source connections.
        let _ = profileWatch.stamp
        let profile = CrossProfile.build(notes: notes, documents: documents)

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header(score: Double(profile.score) / 100)
                    .reveal(appeared, delay: 0.05)

                grid(days: days)
                    .padding(.top, 20)
            }
            .padding(.horizontal, margin)
            .padding(.top, 16)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .scrollDisabled(boardHolding)
        .skyBackground(.dusk, entrance: .none)
        .preferredColorScheme(.light)
        .onAppear {
            updatedAt = .now
            if reduceMotion {
                appeared = true
            } else {
                withAnimation { appeared = true }
            }
        }
        .enableInjection()
    }

    // MARK: Header

    /// The day as an eyebrow over the greeting, with the memoji in its score ring
    /// top-right, level with the eyebrow.
    private func header(score: Double) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Eyebrow(Self.dayLine(.now), color: Sky.dusk.eyebrow)
                    // The greeting a step down, so the name leads.
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Self.greeting(.now)),")
                            .font(Typography.cardTitle)
                            .foregroundStyle(Theme.ink.opacity(0.72))
                        // The name, and beside it Construct's pixel eyes in the pebbles' purple, the eyes as tall
                        // as the name's lowercase letters (3pt squares).
                        HStack(alignment: .center, spacing: 10) {
                            Text(name)
                                .font(Typography.heading)
                                .lineLimit(1)
                                .minimumScaleFactor(0.4)
                                .foregroundStyle(Theme.ink)
                            PixelEyes(cell: 3)
                                .accessibilityHidden(true)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
                .padding(.top, 4)
                Spacer(minLength: 0)
                // You as a lit glass ball in the score ring, as in My Health's header (Construct's icon
                // plate, one ball; no shadows).
                IconPlateRow(items: [.you(score: Int((score * 100).rounded())) { openProfile() }])
            }

            // My Health on its own, full width; with My Fitness on, My Health and My Fitness as a stack of
            // cards (`PeekDeck`, as Lab Reports and Prescriptions). (The Today tile was removed: the Today band
            // under the shortcuts says the same and opens the day's cards; Today at a glance is linked from there.)
            heroCards(score: Int((score * 100).rounded()))

            // The shortcuts as Construct's pebble pills, piled on the Today band right under them: no gap,
            // their lowest edges reaching down to the band's words, as if it holds them up.
            // Still: nothing fills by itself (no walking fill, none picked to start); a tap fills one.
            PebblePills(items: pebbles, pick: -1, autoplay: false)
                .padding(.top, 14)
                .padding(.bottom, -10)
                .zIndex(1)
        }
        .padding(.horizontal, 4)
    }


    // MARK: Quick tiles

    static func band(_ score: Int) -> String {
        switch score {
        case 85...: "Excellent"
        case 70..<85: "Good"
        case 50..<70: "Fair"
        default: "Needs attention"
        }
    }

    enum HeroCard: String, CaseIterable, Identifiable {
        case health, fitness
        var id: String { rawValue }
    }

    /// My Health alone, or with My Fitness on, the two as a stack: swipe the front card sideways for the
    /// other, tap to open My Health on that side. See DESIGN.md › My Fitness.
    @ViewBuilder
    private func heroCards(score: Int) -> some View {
        if UserProfile.current.fitnessEnabled {
            PeekDeck(
                items: HeroCard.allCases,
                onOpen: { card in
                    healthMode = card == .fitness ? "fitness" : "health"
                    onProfile()
                },
                label: { $0 == .fitness ? "My Fitness, \(fitnessLine)" : "My Health, score \(score), \(HomeView.band(score))" },
                tint: { $0 == .fitness ? FitnessStyle.accent : Theme.Card.myHealth }
            ) { card, _, _ in
                switch card {
                case .health: myHealthFace(score: score, plane: false)
                case .fitness: myFitnessFace
                }
            }
            .onAppear { fitnessSky.hold(at: DriftMotion.length - Double(cardNight.minute)) }
            .onChange(of: cardNight.minute) { _, minute in
                fitnessSky.hold(at: DriftMotion.length - Double(minute))
            }
        } else {
            myHealthTile(score: score)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// My Health: goals, workouts, medicines, challenges and the Health Profile.
    /// A purple card with the score, its band, and a bar for the score.
    private func myHealthTile(score: Int) -> some View {
        Button {
            healthMode = "health"
            onProfile()
        } label: {
            myHealthFace(score: score, plane: true)
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("My Health, score \(score), \(HomeView.band(score))")
        .accessibilityHint("Goals, workouts, medicines, challenges and your Health Profile")
        .accessibilityAddTraits(.isButton)
    }

    /// My Health's face: MY HEALTH, the score and its band, and a bar for the score.
    private func myHealthFace(score: Int, plane: Bool) -> some View {
            bigTile(tint: DepthTint(base: Theme.Card.myHealth, light: Color(hex: 0xC9BEF7)), plane: plane) {
                // The icon is gone; its room is kept, so the words stay where they were.
                Color.clear.frame(width: 38, height: 38)
            } content: {
                // Construct's script over (the heavy word, no handwriting): "MY HEALTH" in white, 150pt wide,
                // reaching up into the icon's old room so the line under it stays where it was.
                ScriptOver(word: "MY HEALTH", scripts: [], tone: .white)
                    .frame(width: 150)
                    .padding(.top, -24)
                    .accessibilityHidden(true)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(score)")
                        .font(Typography.numeral(30))
                        .contentTransition(.numericText())
                    Text(HomeView.band(score))
                        .font(Typography.caption)
                        .fontWeight(.semibold)
                        .opacity(0.85)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                GeometryReader { geo in
                    Capsule().fill(.white.opacity(0.3))
                        .overlay(alignment: .leading) {
                            Capsule().fill(.white).frame(width: max(6, geo.size.width * Double(score) / 100))
                        }
                }
                .frame(height: 6)
                .padding(.top, 2)
            }
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Today's food against the target, for the My Fitness card.
    private var fitnessToday: (eaten: Double, target: Int) {
        let today = foods.filter { Calendar.current.isDateInToday($0.day) }.reduce(0) { $0 + $1.calories }
        return (today, FitnessTargets.today.calories)
    }

    private var fitnessLine: String {
        let (eaten, target) = fitnessToday
        if UserProfile.current.details.hideCalories ?? false { return eaten > 0 ? "food logged today" : "log your first meal" }
        return "\(FoodText.kcal(max(0, Double(target) - eaten))) kcal left"
    }

    /// My Fitness's face: MY FITNESS, the calories left today (or what's logged, with numbers hidden),
    /// and a bar for what's eaten against the target. On the same night as My Health's.
    private var myFitnessFace: some View {
        let (eaten, target) = fitnessToday
        let hide = UserProfile.current.details.hideCalories ?? false
        let left = Double(target) - eaten
        return bigTile(tint: Theme.Depth.food, plane: false, sky: fitnessSky) {
            Color.clear.frame(width: 38, height: 38)
        } content: {
            ScriptOver(word: "MY FITNESS", scripts: [], tone: .white)
                .frame(width: 170)
                .padding(.top, -24)
                .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if hide {
                    Text(eaten > 0 ? "Food logged" : "Log a meal")
                        .font(Typography.button)
                } else {
                    Text(FoodText.kcal(abs(left)))
                        .font(Typography.numeral(30))
                        .contentTransition(.numericText())
                    Text(left >= 0 ? "kcal left" : "kcal over")
                        .font(Typography.caption)
                        .fontWeight(.semibold)
                        .opacity(0.85)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            GeometryReader { geo in
                Capsule().fill(.white.opacity(0.3))
                    .overlay(alignment: .leading) {
                        Capsule().fill(.white).frame(width: max(6, geo.size.width * min(1, hide ? 0 : eaten / Double(max(target, 1)))))
                    }
            }
            .frame(height: 6)
            .padding(.top, 2)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// A tall card on the splash's night (Drift's landscape, drifting towards morning by itself) with the
    /// splash's man (look up) on the right: the badge top-left and an arrow top-right, then the content
    /// stacked below in white. No shadow.
    private func bigTile<Badge: View, Content: View>(tint: DepthTint, plane: Bool = true, sky: DriftMotion? = nil, @ViewBuilder badge: () -> Badge, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                badge()
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 26, height: 26)
                    .background(.white.opacity(0.22), in: Circle())
            }
            .padding(.bottom, 8)
            content()
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .multilineTextAlignment(.leading)
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frame(minHeight: 150)
        .background {
            ZStack(alignment: .bottomTrailing) {
                DriftLandscape(motion: sky ?? cardNight, framing: .card)
                // The man, standing on the right, his shoulders running off the bottom; he looks up by himself.
                // Small enough that his whole head shows (the picture 1.05 × the strip, about 147pt tall), and
                // a little lower, so his shoulders run off the bottom edge.
                LookUpScene(figureWidth: 1.05, showsGround: false, showsBeam: false, interactive: false)
                    .frame(width: 210)
                    .offset(y: 18)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 1))
            .accessibilityHidden(true)
        }
        // On the quest's plane, as My Health's hero: it tilts in perspective, sways a little by itself and
        // turns under a sideways drag; a tap still opens My Health. No thickness. Not in the stack, where a
        // sideways drag brings the next card forward.
        .modifier(OnQuestPlaneHome(enabled: plane))
    }

    // MARK: Shortcuts

    /// The shortcuts as pebbles: the first four of Mind, Women's Health, Men's Health, Ask Care+ and
    /// Water (Water drops off when both Women's and Men's Health are on; it's also on My Health).
    private var pebbles: [PebblePills.Item] {
        let person = UserProfile.current
        var items: [PebblePills.Item] = [PebblePills.Item(id: "mind", title: "Mind", color: MindStyle.accent, label: "Mind") { openMind() }]
        if person.womensHealthEnabled {
            items.append(PebblePills.Item(id: "women", title: "Women's\nHealth", color: CyclePhase.menstrual.color, label: "Women's Health", action: onOpenWomensHealth))
        }
        if person.mensHealthEnabled {
            items.append(PebblePills.Item(id: "men", title: "Men's\nHealth", color: MenStyle.accent, label: "Men's Health", action: onOpenMensHealth))
        }
        // Ask Care+ fills orange (the purple is the Today pebble's).
        items.append(PebblePills.Item(id: "care", title: "Ask\nCare+", color: Theme.Metric.orange, label: "Ask Care+") {
            openCare(.profile(CrossProfile.build(notes: notes, documents: documents)))
        })
        items.append(PebblePills.Item(id: "water", title: "Log\nwater", color: Theme.Card.metrics, label: "Log water", action: onOpenWater))
        var pile = Array(items.prefix(4))
        // The fifth pebble, top left: Today (the day's to-dos), always filled in My Health's purple; it never
        // takes part in the walking fill. It opens Today's cards (the Today band is commented out for now).
        // The logs are read so a dose, rating or session logged anywhere refreshes the count.
        let _ = (doseLogs.count, goalLogs.count, workoutLogs.count, challengeLogs.count)
        let day = TodayPlanner.build(medications: medications, plan: plans.first, challenges: challenges, goals: goals, profile: CrossProfile.build(notes: notes, documents: documents), person: person, notes: notes, documents: documents)
        let state = day.left == 0 ? (day.done > 0 ? "All done" : "Nothing due") : "\(day.left) to do"
        pile.append(PebblePills.Item(id: "today", title: "Today\n\(state)", color: Theme.Card.myHealth, label: "Today, \(state.lowercased())", fixed: true, action: onOpenTodayCards))
        return pile
    }

    // MARK: Cards

    /// The four areas as a board of 3D cards you can rearrange (hold, drag, throw). The board places
    /// and moves them; each card keeps its own look. See HealthBoard.swift and DESIGN.md › Home.
    private func grid(days: [DaySnapshot]) -> some View {
        HealthBoard(tiles: HomeTile.standard, storageKey: "home.cardOrder", header: "Your health picture", isHolding: $boardHolding, appeared: appeared, onOpen: { open($0) }) { tile in
            switch tile {
            case .metrics:
                metricsCard(days: days)
            case .labs:
                HomeCard(title: "Lab\nReports", line: labsLine, tint: Theme.Depth.labs, stacksArt: true) {
                    art("HomeLabReports").frame(maxWidth: 92, maxHeight: 92)
                        .padding([.trailing, .bottom], 12)
                }
            case .symptoms:
                HomeCard(title: "Symptom\nRegistry", line: symptomsLine, tint: Theme.Depth.symptoms, stacksArt: true) {
                    art("HomeSymptomRegistry").frame(maxHeight: 92)
                        .padding(.trailing, 16)
                        .padding(.bottom, 12)
                }
            case .prescriptions:
                HomeCard(title: "Prescriptions", line: prescriptionsLine, tint: Theme.Depth.prescriptions, textReserve: 116, centersText: true) {
                    // Centred on the right, lifted so it just breaks the top edge.
                    art("HomePrescriptions").frame(width: 112)
                        .padding(.trailing, 18)
                        .offset(y: -12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                }
            }
        }
    }

    /// Opens a card's area, unless it was just being moved on the board.
    private func open(_ tile: HomeTile) {
        guard !boardHolding else { return }
        switch tile {
        case .metrics: onOpen(.dailyMetrics)
        case .labs: onOpen(.labReports)
        case .symptoms: onOpen(.symptomRegistry)
        case .prescriptions: onOpen(.prescriptions)
        }
    }

    private func metricsCard(days: [DaySnapshot]) -> some View {
        let today = days.last
        let steps = (today?.steps ?? 0).formatted(.number.precision(.fractionLength(0)))
        return HomeCard(
            title: "Daily\nMetrics",
            line: "\(formatDuration(minutes: MetricsSample.sleep.totalMinutes)) sleep · \(steps) steps",
            tint: Theme.Depth.metrics,
            sparkline: days.suffix(7).map(\.steps)
        ) {
            art("HomeDailyMetrics").frame(height: 196)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }

    private func art(_ name: String) -> some View {
        Image(name)
            .resizable()
            .scaledToFit()
            .shadow(color: .black.opacity(0.18), radius: 7, y: 12)
            .accessibilityHidden(true)
    }

    // MARK: Live lines

    private var labsLine: String {
        let reports = documents.filter { $0.kind == .labReport }
        guard let latest = reports.first else { return "Add your first report" }
        return "\(reports.count) report\(reports.count == 1 ? "" : "s") · latest \(latest.createdAt.challengeDay)"
    }

    private var symptomsLine: String {
        guard let last = notes.last else { return "No notes yet" }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: last.createdAt), to: calendar.startOfDay(for: .now)).day ?? 0
        return days == 0 ? "Noted today" : "\(days) day\(days == 1 ? "" : "s") symptom-free"
    }

    private var prescriptionsLine: String {
        let prescriptions = documents.filter { $0.kind == .prescription }
        guard !prescriptions.isEmpty else { return "Your entire medical history in one place" }
        let month = prescriptions.filter { Calendar.current.isDate($0.createdAt, equalTo: .now, toGranularity: .month) }.count
        return month > 0 ? "\(month) added this month · \(prescriptions.count) on file" : "\(prescriptions.count) on file"
    }

    // MARK: Dates

    /// "Monday · 16 Nov".
    static func dayLine(_ date: Date) -> String {
        "\(date.formatted(.dateTime.weekday(.wide))) · \(date.formatted(.dateTime.day())) \(date.formatted(.dateTime.month(.abbreviated)))"
    }

    static func greeting(_ date: Date) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }
}

// MARK: - Card

/// A depth card with a title and live line top-left, and art placed by the caller.
private struct HomeCard<Art: View>: View {
    let title: String
    let line: String
    let tint: DepthTint
    /// A week of values drawn as a small line under the live line.
    var sparkline: [Double]? = nil
    /// Width kept free on the right for art that sits beside the text.
    var textReserve: CGFloat = 0
    /// Centres the text vertically, for wide cards with the art beside it.
    var centersText = false
    /// Puts the art in the space under the text (bottom-right, shrinking to fit)
    /// instead of behind it, so a two-line live line never runs over the art.
    var stacksArt = false
    @ViewBuilder let art: Art

    /// Just the face: the board under it handles tap (open) and hold (move).
    var body: some View {
        Group {
            if stacksArt {
                VStack(alignment: .leading, spacing: 4) {
                    // The text always gets its full height; the art takes what's left.
                    text
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 20)
                        .padding(.top, 22)
                        .layoutPriority(1)
                    art
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            } else {
                ZStack(alignment: .topLeading) {
                    art
                    text
                        .padding(.leading, 20)
                        .padding(.trailing, 20 + textReserve)
                        .padding(.vertical, 22)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: centersText ? .leading : .topLeading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .depthCard(tint, radius: 30)
        // A key: the face sits on a thick edge in a darker shade of its own colour.
        .keyFace(edge: tint.base.mix(with: .black, by: 0.3), radius: 30)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title.replacingOccurrences(of: "\n", with: " ")))
        .accessibilityValue(Text(line))
        .accessibilityAddTraits(.isButton)
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(Typography.cardTitle)
                .fixedSize(horizontal: false, vertical: true)
                .minimumScaleFactor(0.8)
            Text(line)
                .font(Typography.caption)
                .opacity(0.92)
                .fixedSize(horizontal: false, vertical: true)
            if let sparkline {
                Sparkline(values: sparkline)
                    .frame(width: 132, height: 28)
                    .padding(.top, 6)
            }
        }
        .foregroundStyle(.white)
    }
}

/// A small line through recent values, ending in a dot (white by default).
struct Sparkline: View {
    let values: [Double]
    var color: Color = .white

    var body: some View {
        GeometryReader { geo in
            let low = values.min() ?? 0
            let span = max((values.max() ?? 1) - low, 1)
            let points = values.enumerated().map { index, value in
                CGPoint(
                    x: geo.size.width * CGFloat(index) / CGFloat(max(values.count - 1, 1)),
                    y: geo.size.height - 4 - (geo.size.height - 8) * CGFloat((value - low) / span)
                )
            }
            ZStack(alignment: .topLeading) {
                SmoothPath(points: points)
                    .stroke(color.opacity(0.9), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                if let last = points.last {
                    Circle().fill(color).frame(width: 7, height: 7).position(last)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A smooth curve through points (Catmull-Rom as cubic Béziers).
struct SmoothPath: Shape {
    let points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 1 else { return path }
        for index in 0..<(points.count - 1) {
            let p0 = points[max(index - 1, 0)]
            let p1 = points[index]
            let p2 = points[index + 1]
            let p3 = points[min(index + 2, points.count - 1)]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        return path
    }
}

#Preview("Male") {
    HomeView(gender: .male)
        .modelContainer(for: [SymptomNote.self, MedicalDocument.self, PersonalGoal.self, Medication.self, DoseLog.self, PersonalChallenge.self, ChallengeLog.self, WorkoutPlan.self, WorkoutLog.self, GoalLog.self], inMemory: true)
}

/// Home's My Health card on the quest's plane (`QuestPlaneCard`): the tilt, sway, lit lip and shadow, no thickness.
private struct OnQuestPlaneHome: ViewModifier {
    var enabled = true

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            QuestPlaneCard(radius: 24, depth: 0, side: ClaySlab.edge.0) { content }
        } else {
            content
        }
    }
}
