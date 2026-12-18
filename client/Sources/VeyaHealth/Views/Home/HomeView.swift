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
    @Environment(\.openProfile) private var openProfile
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query private var medications: [Medication]
    @Query(sort: \MedicalDocument.createdAt, order: .reverse) private var documents: [MedicalDocument]
    // Today's to-dos for the glass slide, as TodayCardsView reads them.
    @Query(sort: \PersonalChallenge.createdAt, order: .reverse) private var challenges: [PersonalChallenge]
    @Query(sort: \PersonalGoal.createdAt) private var goals: [PersonalGoal]
    @Query(sort: \WorkoutPlan.createdAt, order: .reverse) private var plans: [WorkoutPlan]
    @Query private var doseLogs: [DoseLog]
    @Query private var goalLogs: [GoalLog]
    @Query private var workoutLogs: [WorkoutLog]
    @Query private var challengeLogs: [ChallengeLog]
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

                today(profile: profile)
                    .padding(.top, 20)
                    .reveal(appeared, delay: 0.1)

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
        // The intro's first photograph behind Home (5 Dec, in place of the dusk sky), and its colours on
        // everything on it (DESIGN.md › Home › On the photograph).
        .screenEntrance(.none)
        .photoGround(.home, still: reduceMotion)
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
                    // The greeting a step down, so the name leads.
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Self.greeting(.now)),")
                            .font(Typography.cardTitle)
                            .foregroundStyle(PhotoGlass.cream.opacity(0.78))
                        // The name, and beside it Construct's pixel eyes in the pebbles' purple, the eyes as tall
                        // as the name's lowercase letters (3pt squares).
                        HStack(alignment: .center, spacing: 10) {
                            Text(name)
                                .font(Typography.heading)
                                .lineLimit(1)
                                .minimumScaleFactor(0.4)
                                .foregroundStyle(PhotoGlass.cream)
                            // In the name's own cream, not purple (5 Dec), so it reads as part of the greeting.
                            PixelEyes(accent: PhotoGlass.cream, cell: 3)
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
        }
        .padding(.horizontal, 4)
    }

    // MARK: Today

    /// Today's to-dos on Construct's glass slide, one at a time, in the same smoked glass as the cards below. A tap opens At a glance
    /// directly (5 Dec; it opened the day's cards first). See DESIGN.md › Home › Today on the glass slide.
    private func today(profile: CrossProfile) -> some View {
        // The logs are read so a dose, rating or session logged anywhere refreshes the list.
        let _ = (doseLogs.count, goalLogs.count, workoutLogs.count, challengeLogs.count)
        let day = TodayPlanner.build(medications: medications, plan: plans.first, challenges: challenges, goals: goals, profile: profile, person: .current, notes: notes, documents: documents)
        return GlassSlide(slides: day.items.map(\.slide), keys: false, onOpen: onOpenToday)
            .frame(maxWidth: .infinity)
    }

    static func band(_ score: Int) -> String {
        switch score {
        case 85...: "Excellent"
        case 70..<85: "Good"
        case 50..<70: "Fair"
        default: "Needs attention"
        }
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
            line: MetricsData.shared.source == .none ? "Connect Apple Health"
                : (MetricsData.shared.isSample ? "Sample · " : "") + "\(formatDuration(minutes: MetricsSample.sleep.totalMinutes)) sleep · \(steps) steps",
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
        return "\(reports.count) report\(reports.count == 1 ? "" : "s") · latest \(latest.createdAt.formatted(.dateTime.day().month(.abbreviated)))"
    }

    private var symptomsLine: String {
        guard let last = notes.last else { return "No notes yet" }
        let calendar = Day.calendar
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: last.createdAt), to: calendar.startOfDay(for: .now)).day ?? 0
        return days == 0 ? "Noted today" : "\(days) day\(days == 1 ? "" : "s") symptom-free"
    }

    private var prescriptionsLine: String {
        let prescriptions = documents.filter { $0.kind == .prescription }
        guard !prescriptions.isEmpty else { return "Your entire medical history in one place" }
        let month = prescriptions.filter { Day.calendar.isDate($0.createdAt, equalTo: .now, toGranularity: .month) }.count
        return month > 0 ? "\(month) added this month · \(prescriptions.count) on file" : "\(prescriptions.count) on file"
    }

    // MARK: Dates

    /// "Monday · 16 Nov".
    static func dayLine(_ date: Date) -> String {
        "\(date.formatted(.dateTime.weekday(.wide))) · \(date.formatted(.dateTime.day())) \(date.formatted(.dateTime.month(.abbreviated)))"
    }

    static func greeting(_ date: Date) -> String {
        switch Day.calendar.component(.hour, from: date) {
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
        // Warm smoked glass on the photograph (5 Dec; the cards were blocks of their own colour), sitting on
        // a lip of the photo's deepest brown that shows only under the face.
        .photoGlass(radius: 30)
        .keyFace(edge: PhotoGlass.lip, radius: 30, hollow: true)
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
                Sparkline(values: sparkline, color: PhotoGlass.cream)
                    .frame(width: 132, height: 28)
                    .padding(.top, 6)
            }
        }
        .foregroundStyle(PhotoGlass.cream)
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

