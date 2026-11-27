import Inject
import SwiftData
import SwiftUI

/// "My Health" (Daylight): opened from the memoji on Home or the dock. A purple
/// hero with the score and the Health Card button, then the user's own health
/// tools as depth cards, each with a live line.
struct MyHealthView: View {
    enum Section: Hashable {
        case healthCard, askCare, mind, history, overallProfile, goals, workouts, medicines, challenges, womensHealth, mensHealth, water
    }

    var name = "there"
    var gender: Gender = .male
    var onOpen: (Section) -> Void = { _ in }

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openProfile) private var openProfile
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query private var medications: [Medication]
    @Query private var goals: [PersonalGoal]
    @Query private var documents: [MedicalDocument]
    @Query(sort: \WorkoutPlan.createdAt, order: .reverse) private var workoutPlans: [WorkoutPlan]
    @Query(sort: \PersonalChallenge.createdAt, order: .reverse) private var challenges: [PersonalChallenge]
    @Query(sort: \ScoreSnapshot.day, order: .reverse) private var snapshots: [ScoreSnapshot]
    @State private var appeared = false
    /// The hero's own night (Drift), drifting by itself.
    @State private var heroNight = DriftMotion()
    /// A card is being held and moved, so the page stays still under it.
    @State private var boardHolding = false
    private let profileWatch = ProfileWatch()

    private let margin: CGFloat = 24
    private let gap: CGFloat = 14

    var body: some View {
        // The Health Profile score: built from the connections across records and profile.
        let _ = profileWatch.stamp
        let profile = CrossProfile.build(notes: notes, documents: documents)
        let points = profile.score

        ScrollView {
            VStack(spacing: gap) {
                header(score: Double(points) / 100)

                // The night card (Drift and the look-up man) with Ask Care+.
                hero(points: points)
                    .padding(.top, 26)
                    .reveal(appeared, delay: 0.05, rise: 20)

                historyButton
                    .reveal(appeared, delay: 0.09, rise: 20)

                // The tools as a board of 3D cards you can rearrange (hold, drag, throw), the same
                // board as Home's. See HealthBoard.swift and DESIGN.md › My Health.
                HealthBoard(
                    tiles: boardTiles,
                    storageKey: "myHealth.cardOrder",
                    gap: gap,
                    revealDelay: 0.12,
                    lead: AnyView(boardTitle(points: points)),
                    isHolding: $boardHolding,
                    appeared: appeared,
                    onOpen: { open($0) }
                ) { card in
                    switch card {
                    case .profile:
                        tile("Overall\nHealth\nProfile", line: "\(profile.band) · \(points)", tint: Theme.Depth.metrics, trailing: false)
                    case .goals:
                        tile("Personal\nGoals and\nChecks", line: goalsLine(.health), tint: Theme.Depth.prescriptions, trailing: true)
                    case .workouts:
                        tile("Personal\nWorkout\nPlans", line: workoutLine, tint: Theme.Depth.symptoms, trailing: false)
                    case .medicines:
                        tile("Medicines\nReminder\nLogging", line: medicinesLine, tint: Theme.Depth.medicines, trailing: true)
                    case .womensHealth:
                        womensHealthCard
                    case .mensHealth:
                        mensHealthCard
                    case .challenges:
                        challengesCard
                    }
                }
            }
            .padding(.horizontal, margin)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .scrollDisabled(boardHolding)
        .skyBackground(.myHealth, entrance: .none)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.light)
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                withAnimation { appeared = true }
            }
        }
        .enableInjection()
    }

    /// Back arrow, then three glass balls (Construct's icon plate): Water, Mind, and the memoji inside the
    /// score ring.
    private func header(score: Double) -> some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "arrow.left")
                    .font(Typography.button)
                    .foregroundStyle(Theme.ink)
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            Spacer()
            // Construct's icon plate: three lit glass balls (icons, so not the async button), the light
            // travelling between them. Water in water blue, Mind in its teal, you in the score's colour
            // with the score ring round it. See DESIGN.md › My Health.
            let points = Int((score * 100).rounded())
            IconPlateRow(items: [
                .symbol("water", "drop.fill", tint: Theme.Card.metrics, label: "Water", hint: "Opens Water: log drinks and see today") {
                    onOpen(.water)
                },
                .symbol("mind", "leaf.fill", tint: MindStyle.accent, label: "Mind", hint: "Opens Mind: mood, check-ins and support") {
                    onOpen(.mind)
                },
                .you(score: points) { openProfile() },
            ])
        }
    }

    /// The screen's title and the score, on the board's line left of Shuffle and Reset (moved off the
    /// hero, so the pool is all picture).
    private func boardTitle(points: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // "My Health" was here; the hero's own "MY HEALTH" says it now.
            Eyebrow("\(name) · score \(points)")
                .accessibilityAddTraits(.isHeader)
        }
    }

    /// The hero, made as Home's My Health card is: Drift's night drifting by itself, the splash's man on the
    /// right looking up now and then, "MY HEALTH" heavy at the top left (script over, no handwriting), and Ask
    /// Care+ (the punch grill) on the left half, in the dawn's apricot. See DESIGN.md › My Health.
    private func hero(points: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ScriptOver(word: "MY HEALTH", scripts: [], tone: .white)
                .frame(width: 170)
                .accessibilityHidden(true)

            Spacer(minLength: 0)

            // Ask Care+ on the left half, clear of the man: Construct's punch grill in the sky's own colour,
            // changing with it as the night drifts (teal at night, apricot at dawn).
            HStack(spacing: 10) {
                NightGrill(night: heroNight) { onOpen(.askCare) }
                    // A little shorter than half the card.
                    .frame(width: 124, height: 48)
                    .accessibilityLabel("Ask Care+")
                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(22)
        .frame(height: 232)
        .background {
            ZStack(alignment: .bottomTrailing) {
                DriftLandscape(motion: heroNight, framing: .card)
                // The man on the right, his whole head in view (about 182pt tall), his shoulders off the bottom.
                LookUpScene(figureWidth: 1.05, showsGround: false, showsBeam: false, interactive: false)
                    .frame(width: 260)
                    // Further right, toward the card's edge.
                    .offset(x: 34, y: 18)
            }
            .accessibilityHidden(true)
        }
        // The whole card is a model on the quest's plane: a thick block of the night's dark land, tilting in
        // perspective, swaying a little by itself and turning under a sideways drag (DESIGN.md › My Health).
        .modifier(OnQuestPlane())
    }

    /// History and reports: the score's last two weeks as a sparkline, and
    /// what's inside (trend, reports, a PDF for the doctor).
    private var historyButton: some View {
        let recent = Array(snapshots.prefix(14).reversed())
        let change = (recent.last?.score ?? 0) - (recent.first?.score ?? 0)
        return Button { onOpen(.history) } label: {
            HStack(spacing: 14) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(Typography.subtext)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(LinearGradient(colors: [Theme.Card.myHealth, Sky.myHealth.eyebrow], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("History and reports")
                        .font(Typography.button)
                        .foregroundStyle(Theme.ink)
                    Text("Score trend · weekly and monthly reports · PDF for your doctor")
                        .font(Typography.caption)
                        .foregroundStyle(Theme.subtle)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                if recent.count > 1 {
                    VStack(alignment: .trailing, spacing: 4) {
                        Sparkline(values: recent.map { Double($0.score) }, color: Sky.myHealth.eyebrow)
                            .frame(width: 56, height: 24)
                        Text("\(change >= 0 ? "+" : "−")\(abs(change)) in 2 wks")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(change >= 0 ? Theme.good : Theme.Metric.orange)
                    }
                    .accessibilityHidden(true)
                }
                Image(systemName: "chevron.right")
                    .font(Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.subtle.opacity(0.7))
            }
            .padding(14)
            .glassCard(radius: 24)
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityHint("Your score over time, weekly and monthly reports, and a PDF for your doctor")
    }

    /// The cards on the board, in their usual order: Women's and Men's Health only when turned on.
    private var boardTiles: [MyHealthTile] {
        var tiles: [MyHealthTile] = [.profile, .goals, .workouts, .medicines]
        if UserProfile.current.womensHealthEnabled { tiles.append(.womensHealth) }
        if UserProfile.current.mensHealthEnabled { tiles.append(.mensHealth) }
        tiles.append(.challenges)
        return tiles
    }

    /// Opens a card, unless it was just being moved on the board.
    private func open(_ card: MyHealthTile) {
        guard !boardHolding else { return }
        switch card {
        case .profile: onOpen(.overallProfile)
        case .goals: onOpen(.goals)
        case .workouts: onOpen(.workouts)
        case .medicines: onOpen(.medicines)
        case .womensHealth: onOpen(.womensHealth)
        case .mensHealth: onOpen(.mensHealth)
        case .challenges: onOpen(.challenges)
        }
    }

    /// A tool's card face. The board under it handles tap (open) and hold (move).
    private func tile(_ title: String, line: String, tint: DepthTint, trailing: Bool) -> some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 0) {
            Text(title)
                .font(Typography.cardTitle)
                .multilineTextAlignment(trailing ? .trailing : .leading)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 14)
            Text(line)
                .font(Typography.caption)
                .opacity(0.92)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: trailing ? .topTrailing : .topLeading)
        .depthCard(tint)
        .keyFace(tint, radius: 28)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title.replacingOccurrences(of: "\n", with: " "))
        .accessibilityValue(line)
        .accessibilityAddTraits(.isButton)
    }

    // MARK: Live lines

    private func goalsLine(_ program: GoalProgram) -> String {
        let set = goals.filter { $0.area.program == program }.count
        if set == 0 { return program == .health ? "Set your first goal" : "Start a plan" }
        let areas = Set(goals.filter { $0.area.program == program }.map(\.area)).count
        return "\(set) set · \(areas) area\(areas == 1 ? "" : "s")"
    }

    /// "Week 2 · 1/3 this week", or an invitation.
    private var workoutLine: String {
        guard let plan = workoutPlans.first else { return "Build your plan" }
        return "Week \(plan.week) · \(plan.doneThisWeek)/\(plan.content.sessions.count) this week"
    }

    private var medicinesLine: String {
        if medications.isEmpty { return "Add a medicine" }
        let next = medications
            .filter { $0.schedule != .asNeeded && $0.isDue(on: .now) }
            .flatMap { medication in medication.times.filter { medication.log(at: $0, on: .now) == nil } }
            .min()
        guard let next else { return "All done today" }
        return "Next: \(MedicationText.time(next))"
    }

    /// Full-width pink card: the title top-left and the streak bottom-left, with
    /// the 3D shapes on the right spilling over the top edge. The art is an
    /// overlay, so it never changes the card's size or pushes the text.
    /// Women's Health: the cycle day and phase (or pregnancy week, weeks since
    /// birth) on a rose depth card with a small cycle ring.
    private var womensHealthCard: some View {
        let person = UserProfile.current
        let cycle = CycleCache.summary
        let line: String = {
            switch person.stage ?? .periods {
            case .pregnant:
                if let due = person.details.dueDate, let progress = PregnancyGuide.progress(due: due) { return "Week \(progress.week) · trimester \(progress.trimester)" }
                return "Add your due date"
            case .postpartum:
                return person.weeksPostpartum.map { "\($0) weeks since birth" } ?? "Add your baby's birth date"
            case .menopause:
                return "Bones, sleep and heart"
            default:
                guard let day = cycle.cycleDay else { return "Log your period to begin" }
                if cycle.lateBy > 0 { return "Period \(cycle.lateBy) days late" }
                return "Day \(day) · \(cycle.phase?.title ?? "")"
            }
        }()
        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Women's\nHealth")
                    .font(Typography.cardTitle)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 14)
                Text(line)
                    .font(Typography.caption)
                    .fontWeight(.semibold)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if person.stage?.tracksCycle ?? true, cycle.hasData {
                // A white disc so every phase colour reads on the rose card,
                // with today's cycle day in the middle.
                CycleWheel(cycle: cycle, line: 9)
                    .frame(width: 84, height: 84)
                    .overlay {
                        if let day = cycle.cycleDay {
                            VStack(spacing: 0) {
                                Text("\(day)")
                                    .font(Typography.numeral(26))
                                    .foregroundStyle(cycle.phase?.color ?? CyclePhase.menstrual.color)
                                Text("day")
                                    .font(Typography.caption)
                                    .foregroundStyle(Theme.subtle)
                            }
                            .accessibilityHidden(true)
                        }
                    }
                    .padding(10)
                    .background(Color.white, in: Circle())
            } else {
                // Construct's icon plate ball, big (92pt) and where the Challenges card's flame stands:
                // its middle 98pt in from the right edge, halfway down. A deeper rose so it reads on the
                // rose card; the plate's light passes over it. No shadows. See DESIGN.md › My Health.
                GlassBall(symbol: person.stage?.symbol ?? "drop.fill",
                          tint: CyclePhase.menstrual.color.mix(with: Color(hex: 0x8A1F3D), by: 0.28),
                          size: 92, travels: true)
                    .padding(.trailing, 30)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(.white)
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .depthCard(DepthTint(base: CyclePhase.menstrual.color, light: Color(hex: 0xF4A7B9)), radius: 30)
        .keyFace(DepthTint(base: CyclePhase.menstrual.color, light: Color(hex: 0xF4A7B9)), radius: 30)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Women's Health, \(line)")
        .accessibilityAddTraits(.isButton)
    }

    /// Men's Health: the latest blood pressure (or what to log first) on a blue
    /// depth card with the award seal turning on the right.
    private var mensHealthCard: some View {
        let summary = MensCache.summary
        let due = MenScreening.applying(to: UserProfile.current).filter { $0.due }.count
        let line: String = {
            if let latest = summary.latest {
                return "BP \(latest.systolic)/\(latest.diastolic) · \(MensSummary.band(latest.systolic, latest.diastolic).title.lowercased())"
            }
            return "Log your blood pressure to begin"
        }()
        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Men's\nHealth")
                    .font(Typography.cardTitle)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 14)
                Text(line)
                    .font(Typography.caption)
                    .fontWeight(.semibold)
                    .fixedSize(horizontal: false, vertical: true)
                if due > 0 {
                    Text("\(due) screening\(due == 1 ? "" : "s") due")
                        .font(Typography.caption)
                        .opacity(0.85)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            // The award seal (as on the Men's health story): the reading and what's due set round it,
            // turning slowly. The card is the button, so the seal lets touches through.
            AwardSeal(
                text: ["Men's health"]
                    + [summary.latest.map { "BP \($0.systolic)/\($0.diastolic)" } ?? "Log your BP"]
                    + (due > 0 ? ["\(due) due"] : []),
                size: 116,
                tone: Color(hex: 0xEEF3F9),
                interactive: false
            )
            .accessibilityHidden(true)
        }
        .foregroundStyle(.white)
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .depthCard(DepthTint(base: MenStyle.accent, light: MenStyle.light), radius: 30)
        .keyFace(DepthTint(base: MenStyle.accent, light: MenStyle.light), radius: 30)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Men's Health, \(line)")
        .accessibilityAddTraits(.isButton)
    }

    /// This week, Monday to Sunday, for the streak flame: kept, today, missed (since the start) or still to come.
    private static func week(of challenge: PersonalChallenge?) -> [StreakFlame.Day] {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        let today = calendar.startOfDay(for: .now)
        guard let monday = calendar.dateInterval(of: .weekOfYear, for: today)?.start else {
            return Array(repeating: .todo, count: 7)
        }
        return (0..<7).map { i in
            let day = calendar.date(byAdding: .day, value: i, to: monday) ?? monday
            guard let challenge else { return day == today ? .today : .todo }
            if challenge.kept(on: day) { return .done }
            if day == today { return .today }
            if day < today && day >= calendar.startOfDay(for: challenge.startDate) { return .missed }
            return .todo
        }
    }

    private var challengesCard: some View {
        let running = challenges.filter { $0.outcome == .active }.max { $0.streak < $1.streak }
        return VStack(alignment: .leading, spacing: 0) {
            Text("Personal\nChallenges")
                .font(Typography.cardTitle)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 14)
            Label(
                running.map { "\($0.streak)-day streak" } ?? "Start a challenge",
                systemImage: running == nil ? "plus.circle.fill" : "flame.fill"
            )
            .font(Typography.caption)
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frame(height: 170)
        .depthCard(Theme.Depth.labs, radius: 30)
        .overlay(alignment: .bottomTrailing) {
            // Construct's streak flame, small and still to the touch: the card itself opens Challenges.
            // Only the fire is drawn bigger (1.4×); the week's dots stay their size.
            StreakFlame(week: Self.week(of: running), streak: running?.streak ?? 0, showsCount: false, onColor: true, flameScale: 1.4)
                .fixedSize()
                .scaleEffect(0.66, anchor: .bottom)
                .frame(width: 176, height: 186, alignment: .bottom)
                .padding(.trailing, 10)
                .padding(.bottom, 10)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
        .keyFace(Theme.Depth.labs, radius: 30)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Personal Challenges")
        .accessibilityAddTraits(.isButton)
    }
}

#Preview("Male") {
    MyHealthView(gender: .male)
        .modelContainer(for: [SymptomNote.self, Medication.self, DoseLog.self, PersonalGoal.self, PersonalChallenge.self, ChallengeLog.self], inMemory: true)
}

/// Ask Care+'s punch grill on the hero's night, coloured by the sky as it drifts: the plate the horizon's
/// colour a little lifted, its holes the land's dark, the light through them a pale wash of the horizon.
/// It follows the night's whole minute (a few times a second), not every frame.
private struct NightGrill: View {
    let night: DriftMotion
    let action: () -> Void

    var body: some View {
        let palette = DriftPalette.at(Double(night.minute))
        PunchGrill(
            tone: palette.low.mix(with: .white, by: 0.15),
            ink: palette.land,
            glint: palette.low.mix(with: .white, by: 0.7),
            action: action
        ) {
            // Nothing on the plate but its holes. VoiceOver still reads "Ask Care+".
            EmptyView()
        }
        .animation(.easeInOut(duration: 0.6), value: night.minute)
    }
}

/// My Health's hero on the quest's plane (`QuestPlaneCard`): the tilt, sway, lit lip and shadow, with no
/// thickness (a side was tried and taken out).
private struct OnQuestPlane: ViewModifier {
    func body(content: Content) -> some View {
        QuestPlaneCard(radius: 28, depth: 0, side: ClaySlab.edge.0) { content }
    }
}
