import Inject
import SwiftData
import SwiftUI

/// "My Health" (Daylight): opened from the memoji on Home or the dock. A purple
/// hero with the score and the Health Card button, then the user's own health
/// tools as depth cards, each with a live line.
struct MyHealthView: View {
    enum Section: Hashable {
        case healthCard, askCare, mind, history, overallProfile, goals, workouts, medicines, challenges, womensHealth, mensHealth, water
        // My Fitness.
        case food, weight, activity, fitnessHistory, fitnessGoals, askCareFitness, fitnessChallenges
    }

    /// Which side is showing, when My Fitness is on.
    enum Mode: String, Hashable { case health, fitness }

    var name = "there"
    var gender: Gender = .male
    /// A place in the app's navbar (`AppNavBar`, ContentView's): no back arrow, and the bar is ContentView's.
    var asTab = false
    var onOpen: (Section) -> Void = { _ in }

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openProfile) private var openProfile
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The photograph the screen stands on: the intro's second page on My Health, the third on My Fitness
    /// (5 Dec). Everything on it takes its colours (DESIGN.md › Home › On the photograph).
    private var photo: PhotoTheme {
        UserProfile.current.fitnessEnabled && modeRaw == Mode.fitness.rawValue ? .fitness : .health
    }
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query private var medications: [Medication]
    @Query private var goals: [PersonalGoal]
    @Query private var documents: [MedicalDocument]
    @Query(sort: \WorkoutPlan.createdAt, order: .reverse) private var workoutPlans: [WorkoutPlan]
    @Query(sort: \PersonalChallenge.createdAt, order: .reverse) private var challenges: [PersonalChallenge]
    @Query(sort: \ScoreSnapshot.day, order: .reverse) private var snapshots: [ScoreSnapshot]
    @Query(sort: \MindLog.day, order: .reverse) private var mindLogs: [MindLog]
    /// My Fitness's Food and Fitness history lights.
    @Query(sort: \FoodEntry.day) private var foods: [FoodEntry]
    @Query(sort: \WeightEntry.day) private var weights: [WeightEntry]
    @State private var appeared = false
    /// My Health or My Fitness: the switch under the header (only with My Fitness on), kept between visits.
    @AppStorage("myHealth.mode") private var modeRaw = Mode.health.rawValue
    /// Today's water, for the Water card's line.
    @AppStorage(WaterLog.key) private var waterDaysJSON = "{}"
    /// A card is being held and moved, so the page stays still under it.
    @State private var boardHolding = false
    /// The cards each side hides (7 Dec), and the sheet that shows or hides them, from the arrow by the title.
    @AppStorage(HiddenCards.myHealthKey) private var hiddenHealth = ""
    @AppStorage(HiddenCards.myFitnessKey) private var hiddenFitness = ""
    @State private var editingCards = false
    /// Profile › Health data › Edit cards: the arrow by the title shows only while it's on.
    @AppStorage(HiddenCards.editingKey) private var cardEditing = false
    private let profileWatch = ProfileWatch()

    private let margin: CGFloat = 24
    private let gap: CGFloat = 14

    var body: some View {
        // The Health Profile score: built from the connections across records and profile.
        let _ = profileWatch.stamp
        let profile = CrossProfile.build(notes: notes, documents: documents)
        let points = profile.score

        let fitnessOn = UserProfile.current.fitnessEnabled
        let fitness = fitnessOn && modeRaw == Mode.fitness.rawValue

        ScrollView {
            VStack(spacing: gap) {
                header(score: Double(points) / 100, title: fitness ? "My Fitness" : "My Health")

                // Construct's blur contexts (5 Dec, in place of the Ask Care+, Water and History cards): the
                // places as soft lights on warm paper. Press one to bring it to the middle, again to open it.
                contexts(fitness: fitness)
                    .padding(.top, 26)
                    .reveal(appeared, delay: 0.05, rise: 20)

                if fitness {
                    MyFitnessSection(gap: gap, appeared: appeared, boardHolding: $boardHolding, onOpen: onOpen)
                } else {
                    healthSide(points: points, profile: profile)
                }
            }
            .padding(.horizontal, margin)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .scrollDisabled(boardHolding)
        .screenEntrance(.none)
        .photoGround(fitness ? .fitness : .health, still: reduceMotion)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                withAnimation { appeared = true }
            }
        }
        .animation(.snappy, value: fitness)
        .animation(.spring(duration: 0.4, bounce: 0.2), value: cardEditing)
        .sheet(isPresented: $editingCards) {
            BoardCardsSheet(
                title: fitness ? "My Fitness" : "My Health",
                cards: fitness ? fitnessCards : healthCards,
                hiddenRaw: fitness ? $hiddenFitness : $hiddenHealth
            )
            .presentationDetents([.medium, .large])
            .photoSheet(fitness ? .fitness : .health)
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(32)
        }
        .enableInjection()
    }

    /// My Health's side: the history row and the board of tools.
    @ViewBuilder
    private func healthSide(points: Int, profile: CrossProfile) -> some View {
        // The tools as a board of 3D cards you can rearrange (hold, drag, throw), the same
        // board as Home's. See HealthBoard.swift and DESIGN.md › My Health.
        HealthBoard(
            tiles: boardTiles,
            storageKey: "myHealth.cardOrder.v2", // v2: Mind took Workouts' place
            gap: gap,
            revealDelay: 0.12,
            lead: AnyView(boardTitle(points: points)),
            isHolding: $boardHolding,
            appeared: appeared,
            onOpen: { open($0) }
        ) { card in
            switch card {
            case .profile:
                tile("Overall\nHealth\nProfile", line: "\(profile.band) · \(points)", tint: Theme.Depth.metrics, trailing: false, embertide: true)
            case .goals:
                tile("Personal\nGoals and\nChecks", line: goalsLine(.health), tint: Theme.Depth.prescriptions, trailing: true)
            case .workouts:
                tile("Personal\nWorkout\nPlans", line: workoutLine, tint: Theme.Depth.symptoms, trailing: false)
            case .mind:
                tile("Mind,\nMood and\nCheck-ins", line: mindLine, tint: Theme.Depth.mind, trailing: false)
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

    /// Back arrow, then two glass balls (Construct's icon plate): Water, and the memoji inside the score
    /// ring. Mind has its own tile on the board now.
    private func header(score: Double, title: String) -> some View {
        HStack(spacing: 8) {
            if !asTab {
                Button { dismiss() } label: {
                    Image(systemName: "arrow.left")
                        .font(Typography.button)
                        .foregroundStyle(photo.cream)
                        .frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
            }
            // The screen's heading (5 Dec: taken off the hero card, which is all photograph now), and beside it
            // a small arrow (7 Dec) that opens the cards to show or hide.
            Text(title)
                .font(Typography.title)
                .foregroundStyle(photo.cream)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.opacity)
                .animation(.easeInOut(duration: 0.3), value: title)
                .accessibilityAddTraits(.isHeader)
            if cardEditing {
                Button { editingCards = true } label: {
                    Image(systemName: "chevron.down")
                        .font(Typography.subtext)
                        .foregroundStyle(photo.cream.opacity(0.85))
                        .frame(width: 30, height: 30)
                        .background(photo.cream.opacity(0.12), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .transition(.scale(scale: 0.6).combined(with: .opacity))
                .accessibilityLabel("Show or hide \(title)'s cards")
            }
            Spacer(minLength: 8)
            // Construct's icon plate: two lit glass balls (icons, so not the async button), the light
            // travelling between them. Water in water blue, you in the score's colour
            // with the score ring round it. See DESIGN.md › My Health.
            let points = Int((score * 100).rounded())
            // Water's ball went on 5 Dec: Water has its own card under the header now.
            IconPlateRow(items: [
                .you(score: points) { openProfile() },
            ])
        }
    }

    /// The screen's title and the score, on the board's line left of Shuffle and Reset (moved off the
    /// hero, so the pool is all picture).
    private func boardTitle(points: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // "My Health" was here; the hero's own "MY HEALTH" says it now.
            Eyebrow("\(name) · score \(points)", color: photo.cream.opacity(0.78))
                .accessibilityAddTraits(.isHeader)
        }
    }

    /// Ask Care+, Water and (on My Health) History as Construct's blur contexts, each light sized by what it
    /// holds: Care+ by the notes and reports it reads, Water by today's drinks, History by the days of score
    /// kept. A light's figures show when it's held; a second press opens it. See DESIGN.md › My Health.
    private func contexts(fitness: Bool) -> some View {
        let today = Double(WaterLog.decode(waterDaysJSON)[WaterLog.dayKey()] ?? 0)
        let waterLine = today > 0
            ? "\(Self.litres(today)) of \(Self.litres(WaterLog.goal)) today"
            : "Nothing logged today"
        let recent = Array(snapshots.prefix(14).reversed())
        let change = (recent.last?.score ?? 0) - (recent.first?.score ?? 0)
        let historyLine = recent.count > 1
            ? "\(change >= 0 ? "+" : "−")\(abs(change)) in 2 wks · reports · PDF"
            : "Score trend · reports · PDF"
        let read = notes.count + documents.count
        let careLine = fitness
            ? "Training, food and recovery"
            : (read > 0 ? "Reads \(read) note\(read == 1 ? "" : "s") and report\(read == 1 ? "" : "s")" : "Questions about your health")
        var items: [BlurContexts.Item] = [
            .init(name: "ASK CARE+", color: Theme.Metric.orange, size: Double(read), note: careLine.uppercased() + "\nTAP AGAIN TO OPEN"),
            .init(name: "WATER", color: Theme.Card.metrics, size: today / 250, note: waterLine.uppercased() + "\nTAP AGAIN TO OPEN"),
        ]
        if fitness {
            // Today's food (the ring and macros card, 5 Dec) and Fitness history (its row), as lights too.
            let summary = FitnessSummary(foods: foods.map(\.snapshot), weights: weights.map(\.snapshot))
            let targets = FitnessTargets.today
            let hide = UserProfile.current.details.hideCalories ?? false
            let eaten = summary.total(on: .now)
            let left = Double(targets.calories) - eaten.calories
            let macros = "P \(FoodText.grams(eaten.protein))/\(targets.protein) G · C \(FoodText.grams(eaten.carbs))/\(targets.carbs) G · F \(FoodText.grams(eaten.fat))/\(targets.fat) G"
            let foodLine = hide ? macros : "\(FoodText.kcal(abs(left))) KCAL \(left >= 0 ? "LEFT" : "OVER")\n" + macros
            let days = Array(summary.recent(14) { $0.calories }.reversed().map(\.value))
            let logged = summary.loggedDays(limit: 400).count
            items.append(.init(name: "FOOD", color: Theme.Depth.food.base, size: eaten.calories / 250, note: foodLine + "\nTAP AGAIN TO OPEN"))
            items.append(.init(name: "FITNESS HISTORY", color: Theme.Card.symptoms, size: Double(logged) / 7, note: "YOUR WEEKS · TRAINING, FOOD, WEIGHT\nTAP AGAIN TO OPEN", chart: days))
        } else {
            items.append(.init(name: "HISTORY", color: Theme.Card.myHealth, size: Double(snapshots.count) / 7, note: historyLine.uppercased() + "\nTAP AGAIN TO OPEN", chart: recent.map { Double($0.score) }))
        }
        return BlurContexts(
            items: items,
            height: 300,
            paper: nil, // only the lights on the photograph: no panel, no edge (5 Dec)
            blur: 20,
            drift: 3,
            onOpen: { name in
                switch name {
                case "WATER": onOpen(.water)
                case "HISTORY": onOpen(.history)
                case "FOOD": onOpen(.food)
                case "FITNESS HISTORY": onOpen(.fitnessHistory)
                default: onOpen(fitness ? .askCareFitness : .askCare)
                }
            }
        )
        .id(fitness)
    }

    /// "1.2 L", "750 ml".
    private static func litres(_ ml: Double) -> String {
        ml >= 1000 ? String(format: "%.1f L", ml / 1000) : "\(Int(ml.rounded())) ml"
    }

    /// The cards on the board, in their usual order: Women's and Men's Health only when turned on.
    /// Every card My Health can show for this person.
    private var allBoardTiles: [MyHealthTile] {
        // Workouts leave the board for My Fitness (with food); Mind takes their place.
        var tiles: [MyHealthTile] = [.profile, .goals, .mind, .medicines]
        if UserProfile.current.womensHealthEnabled { tiles.append(.womensHealth) }
        if UserProfile.current.mensHealthEnabled { tiles.append(.mensHealth) }
        tiles.append(.challenges)
        return tiles
    }

    /// The cards on the board: all but the hidden ones; Overall Health Profile can't be hidden.
    private var boardTiles: [MyHealthTile] {
        let hidden = HiddenCards.decode(hiddenHealth)
        return allBoardTiles.filter { $0 == .profile || !hidden.contains($0.rawValue) }
    }

    private var healthCards: [BoardCardsSheet.Card] {
        allBoardTiles.map { tile in
            switch tile {
            case .profile: .init(id: tile.rawValue, name: "Overall Health Profile", symbol: "heart.text.square.fill", locked: true)
            case .goals: .init(id: tile.rawValue, name: "Personal Goals and Checks", symbol: "target")
            case .workouts: .init(id: tile.rawValue, name: "Personal Workout Plans", symbol: "figure.run")
            case .mind: .init(id: tile.rawValue, name: "Mind, Mood and Check-ins", symbol: "brain.head.profile")
            case .medicines: .init(id: tile.rawValue, name: "Medicines Reminder Logging", symbol: "pills.fill")
            case .womensHealth: .init(id: tile.rawValue, name: "Women's Health", symbol: "figure.stand.dress")
            case .mensHealth: .init(id: tile.rawValue, name: "Men's Health", symbol: "figure.stand")
            case .challenges: .init(id: tile.rawValue, name: "Personal Challenges", symbol: "flame.fill")
            }
        }
    }

    /// My Fitness's cards: any of them can be hidden.
    private var fitnessCards: [BoardCardsSheet.Card] {
        FitnessTile.standard.map { tile in
            switch tile {
            case .food: .init(id: tile.rawValue, name: "Food and Calories", symbol: "fork.knife")
            case .workouts: .init(id: tile.rawValue, name: "Personal Workout Plans", symbol: "figure.run")
            case .weight: .init(id: tile.rawValue, name: "Weight and Body", symbol: "scalemass.fill")
            case .goals: .init(id: tile.rawValue, name: "Fitness Goals and Checks", symbol: "target")
            case .activity: .init(id: tile.rawValue, name: "Activity", symbol: "flame.fill")
            case .challenge: .init(id: tile.rawValue, name: "Fitness Challenges", symbol: "trophy.fill")
            }
        }
    }

    /// Opens a card, unless it was just being moved on the board.
    private func open(_ card: MyHealthTile) {
        guard !boardHolding else { return }
        switch card {
        case .profile: onOpen(.overallProfile)
        case .goals: onOpen(.goals)
        case .workouts: onOpen(.workouts)
        case .mind: onOpen(.mind)
        case .medicines: onOpen(.medicines)
        case .womensHealth: onOpen(.womensHealth)
        case .mensHealth: onOpen(.mensHealth)
        case .challenges: onOpen(.challenges)
        }
    }

    /// A tool's card face. The board under it handles tap (open) and hold (move).
    /// `embertide`: Construct's Embertide gradient behind the words instead of the glass (Overall Health Profile,
    /// 5 Dec, asked for).
    private func tile(_ title: String, line: String, tint: DepthTint, trailing: Bool, embertide: Bool = false) -> some View {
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
        .foregroundStyle(photo.cream)
        .padding(.horizontal, 22)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: trailing ? .topTrailing : .topLeading)
        .background {
            if embertide {
                // The settings asked for (5 Dec): slower, no grain, a little smaller, and light (the darks raised
                // and a veil of its cream laid over).
                EmbertideGradient(speed: 0.3, grain: 0, size: 0.85, lift: 1.0)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(photo.cream.opacity(0.16), lineWidth: 1))
            }
        }
        .modifier(TileGlass(on: !embertide, radius: 28))
        .keyFace(edge: photo.lip, radius: 28, hollow: !embertide)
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

    /// "Feeling good today", the last mood, or an invitation.
    private var mindLine: String {
        guard let last = mindLogs.first(where: { $0.kind == .mood }), let mood = last.values.first else {
            return "How are you feeling?"
        }
        let word = MindStyle.words[min(max(Int(mood.rounded()) - 1, 0), 4)]
        if Day.calendar.isDateInToday(last.day) { return "Feeling \(word.lowercased()) today" }
        return "Last: \(word) · check in"
    }

    private var medicinesLine: String {
        if medications.isEmpty { return "Add a medicine" }
        let open = medications
            .filter { $0.schedule != .asNeeded && $0.isDue(on: Day.today) }
            .flatMap { medication in medication.dueTimes(on: Day.today).filter { medication.log(at: $0, on: Day.today) == nil } }
        guard !open.isEmpty else { return "All done today" }
        // "Next" is the next one still to come; doses already past are late, not next ("Next: 9:00 AM" at 11 PM).
        let parts = Day.calendar.dateComponents([.hour, .minute], from: .now)
        let minuteNow = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let late = open.filter { $0 < minuteNow }.count
        guard let next = open.filter({ $0 >= minuteNow }).min() else { return "\(late) late today" }
        return late == 0 ? "Next: \(MedicationText.time(next))" : "\(late) late · next \(MedicationText.time(next))"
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
                // Construct's Venn circles (5 Dec, swapped here from Personal Challenges): four circles, one
                // per phase of the cycle, the light walking between them.
                VennRings(count: 4, tint: photo.cream)
                    .frame(width: 160, height: 120)
            }
        }
        .foregroundStyle(photo.cream)
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .photoGlass(radius: 30)
        .keyFace(edge: photo.lip, radius: 30, hollow: true)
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
        .foregroundStyle(photo.cream)
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .photoGlass(radius: 30)
        .keyFace(edge: photo.lip, radius: 30, hollow: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Men's Health, \(line)")
        .accessibilityAddTraits(.isButton)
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
        .foregroundStyle(photo.cream)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frame(height: 170)
        .photoGlass(radius: 30)
        .overlay(alignment: .trailing) {
            // Construct's orbit text (5 Dec, in place of the streak flame; swapped here from Women's Health):
            // "Personal Challenges" round the ring in the photograph's light, the streak turning the other
            // way on the inked disc, a sparkle in the middle. It plays by itself; a tap on the card opens it.
            let streak = running.map { "\($0.streak)-day streak" } ?? "Start a challenge"
            OrbitText(
                text: "Personal Challenges",
                inner: streak,
                glyph: .sparkle,
                ink: Color(hex: 0x16150F),
                ring: photo.cream,
                paper: photo.cream,
                interactive: false,
                label: "Personal Challenges. \(streak)."
            )
            .frame(width: 124, height: 124)
            .padding(.trailing, 22)
        }
        .keyFace(edge: photo.lip, radius: 30, hollow: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Personal Challenges")
        .accessibilityAddTraits(.isButton)
    }
}

#Preview("Male") {
    MyHealthView(gender: .male)
        .modelContainer(for: [SymptomNote.self, Medication.self, DoseLog.self, PersonalGoal.self, PersonalChallenge.self, ChallengeLog.self, FoodEntry.self, WeightEntry.self, FoodRecipe.self, WorkoutPlan.self, MindLog.self, ScoreSnapshot.self], inMemory: true)
}

/// The board tile's smoked glass, unless the tile brings its own ground (Embertide).
private struct TileGlass: ViewModifier {
    let on: Bool
    let radius: CGFloat
    func body(content: Content) -> some View {
        if on { content.photoGlass(radius: radius) } else { content }
    }
}
