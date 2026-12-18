import SwiftData
import SwiftUI

// MARK: - What's left today

/// One thing to do today, as a card in Home's carousel.
struct TodayItem: Identifiable {
    enum Kind {
        case dose(Medication, minute: Int)
        case workout(WorkoutPlan, PlanSession)
        case challenge(PersonalChallenge)
        case checkIn(PersonalGoal, GoalCheckIn)
        case alert(CrossInsight)
        /// A check that went off today.
        case checkAlert(PersonalGoal, CheckStatus)
        /// Women's health: log today (a period day, or how you feel).
        case bodyLog(title: String, detail: String)
        case pregnancyVisit(PregnancyGuide.Visit)
        case screening(Screening)
        /// Men's health: a reading or check-in worth doing today.
        case mensLog(MensLogKind, title: String, detail: String)
        case menScreening(MenScreening)
        /// Mindfulness: today's mood, a check-in, or support after a hard check-in.
        case mind(title: String, detail: String, urgent: Bool)
        case profile(answered: Int, total: Int)
        /// Nothing left to do (or nothing was due).
        case allDone(done: Int)
    }

    let id: String
    let kind: Kind
    /// Lower comes first.
    let priority: Int
}

/// Builds today's list from the medicines, the workout plan, running challenges,
/// goals that need a check-in, the Health Profile and the profile itself. Each
/// drops off once it's done. See DESIGN.md › Home › Today.
@MainActor
enum TodayPlanner {
    struct Day {
        /// The to-dos, or one "All done" when there are none.
        let items: [TodayItem]
        let left: Int
        /// Done today, across the same kinds.
        let done: Int
    }

    static func build(
        medications: [Medication],
        plan: WorkoutPlan?,
        challenges: [PersonalChallenge],
        goals: [PersonalGoal],
        profile: CrossProfile,
        person: UserProfile,
        notes: [SymptomNote] = [],
        documents: [MedicalDocument] = [],
        now: Date = VeyaHealth.Day.now
    ) -> Day {
        // Women's and Men's Health goals and checks rest while their switch is off.
        let goals = goals.filter { $0.area.isOn(for: person) }
        let calendar = VeyaHealth.Day.calendar
        let minuteNow = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let today = VeyaHealth.Day.key(of: now, calendar: calendar)
        var items: [TodayItem] = []
        var done = 0

        // Something prescribed that clashes with an allergy comes first.
        for insight in profile.insights where insight.id.hasPrefix("you-allergy-") {
            items.append(TodayItem(id: insight.id, kind: .alert(insight), priority: 0))
        }

        // Checks that went off, until they're seen.
        let records = CheckEngine.Records(notes: notes, documents: documents, medications: medications, plan: plan, goals: goals)
        for goal in goals where goal.kind == .check && !CheckEngine.isDismissed(goal, now: now) {
            let status = CheckEngine.status(for: goal, records: records, now: now)
            if status.state == .triggered {
                items.append(TodayItem(id: "check-\(CheckEngine.key(goal))", kind: .checkAlert(goal, status), priority: 5))
            }
        }

        // Each medicine's next dose, once it's within 3 hours or overdue.
        for medication in medications where medication.schedule != .asNeeded && medication.isDue(on: today) {
            var nextShown = false
            for minute in medication.dueTimes(on: today).sorted() {
                let log = medication.log(at: minute, on: today)
                if log?.takenAt != nil || log?.skipped == true {
                    done += 1
                    continue
                }
                guard !nextShown, minute <= minuteNow + 180 else { continue }
                nextShown = true
                let overdue = minute < minuteNow
                items.append(TodayItem(id: "dose-\(medication.persistentModelID.hashValue)-\(minute)", kind: .dose(medication, minute: minute), priority: overdue ? 10 : 20))
            }
        }

        // Today's workout.
        if let plan, let session = plan.session(on: today) {
            if plan.log(for: session, on: today)?.done == true {
                done += 1
            } else {
                items.append(TodayItem(id: "workout-\(session.id)", kind: .workout(plan, session), priority: 30))
            }
        }

        // Running challenges not logged yet.
        for challenge in challenges where challenge.outcome == .active {
            if challenge.log(on: today) != nil {
                done += 1
            } else {
                items.append(TodayItem(id: "challenge-\(challenge.persistentModelID.hashValue)", kind: .challenge(challenge), priority: 35))
            }
        }

        // Goals that need a check-in.
        for goal in goals {
            guard let checkIn = goal.checkIn else { continue }
            if goal.log(on: today) != nil {
                done += 1
            } else {
                items.append(TodayItem(id: "goal-\(goal.persistentModelID.hashValue)", kind: .checkIn(goal, checkIn), priority: 50))
            }
        }

        // Women's health.
        if person.womensHealthEnabled, let stage = person.stage ?? .some(.periods) {
            let cycle = CycleCache.summary
            let loggedToday = CycleCache.days.contains { VeyaHealth.Day.calendar.isDateInToday($0.day) }
            if !loggedToday, stage.tracksCycle {
                let nextIn = cycle.nextStart.map { VeyaHealth.Day.calendar.dateComponents([.day], from: VeyaHealth.Day.calendar.startOfDay(for: now), to: $0).day ?? 99 } ?? 99
                if cycle.phase == .menstrual {
                    items.append(TodayItem(id: "body-log", kind: .bodyLog(title: "Log your period today", detail: "Flow and how you feel, so predictions get better."), priority: 40))
                } else if cycle.lateBy > 0 || nextIn <= 1 {
                    items.append(TodayItem(id: "body-log", kind: .bodyLog(title: cycle.lateBy > 0 ? "Has your period started?" : "Your period may start soon", detail: "Log it when it does: one tap."), priority: 40))
                } else if !cycle.hasData {
                    items.append(TodayItem(id: "body-log", kind: .bodyLog(title: "Log your last period", detail: "One date is enough to start predicting your cycle."), priority: 75))
                }
            } else if !loggedToday, stage == .pregnant || stage == .postpartum || stage == .perimenopause || stage == .menopause {
                items.append(TodayItem(id: "body-log", kind: .bodyLog(title: "How's your body today?", detail: stage == .pregnant ? "Nausea, swelling, sleep: a quick log helps your doctor." : "A quick log of how you feel."), priority: 48))
            }
            if stage == .pregnant, let due = person.details.dueDate, let progress = PregnancyGuide.progress(due: due),
               let visit = PregnancyGuide.visits.first(where: { $0.weeks.contains(progress.week) && !(person.details.visitsDone ?? []).contains($0.id) }) {
                items.append(TodayItem(id: "visit-\(visit.id)", kind: .pregnancyVisit(visit), priority: 55))
            }
            if let due = Screening.applying(to: person).first(where: { $0.due }) {
                items.append(TodayItem(id: "screening-\(due.screening.id)", kind: .screening(due.screening), priority: 70))
            }
        }

        // Men's health.
        if person.mensHealthEnabled {
            let summary = MensCache.summary
            let days = { (date: Date) in VeyaHealth.Day.calendar.dateComponents([.day], from: date, to: now).day ?? 0 }
            if let latest = summary.latest, latest.systolic >= 140 || latest.diastolic >= 90, days(latest.day) >= 1 {
                items.append(TodayItem(id: "men-bp", kind: .mensLog(.bloodPressure, title: "Check your blood pressure again", detail: "Last time it was \(latest.systolic)/\(latest.diastolic). A few mornings in a row tell your doctor more."), priority: 42))
            } else if summary.latest.map({ days($0.day) >= 30 }) ?? true {
                items.append(TodayItem(id: "men-bp", kind: .mensLog(.bloodPressure, title: "Log your blood pressure", detail: summary.latest == nil ? "A home monitor or the pharmacy: one reading starts your record." : "It's been a month since the last reading."), priority: 72))
            }
            if summary.mood.map({ days($0.day) >= 14 }) ?? true {
                items.append(TodayItem(id: "men-mood", kind: .mensLog(.mood, title: "How have you been?", detail: "Two quick questions, every couple of weeks."), priority: 66))
            }
            if (person.age ?? 0) >= 40, summary.prostate.map({ days($0.day) >= 90 }) ?? true {
                items.append(TodayItem(id: "men-prostate", kind: .mensLog(.prostate, title: "Prostate check", detail: "Seven questions about peeing. Your score helps your doctor."), priority: 78))
            }
            if let due = MenScreening.applying(to: person).first(where: { $0.due }) {
                items.append(TodayItem(id: "screening-\(due.screening.id)", kind: .menScreening(due.screening), priority: 70))
            }
        }

        // Mindfulness.
        let mind = MindCache.summary
        let daysSince = { (date: Date) in VeyaHealth.Day.calendar.dateComponents([.day], from: date, to: now).day ?? 99 }
        if mind.safetyFlag {
            items.append(TodayItem(id: "mind-help", kind: .mind(title: "Support is here", detail: "Your last check-in mentioned thoughts of harming yourself. Help lines are one tap away.", urgent: true), priority: 1))
        }
        if person.womensHealthEnabled, person.isPregnant || person.isPostpartum, mind.latest(.epds).map({ daysSince($0.day) >= 28 }) ?? true {
            items.append(TodayItem(id: "mind-epds", kind: .mind(title: person.isPregnant ? "How are you feeling, really?" : "How are you doing since the birth?", detail: "Ten quick questions your midwife uses. Your answers are private to your account.", urgent: false), priority: 50))
        } else if (mind.lowRun >= 3 || (mind.average ?? 5) < 2.5), mind.latest(.phq9).map({ daysSince($0.day) >= 14 }) ?? true {
            items.append(TodayItem(id: "mind-check", kind: .mind(title: "A few low days lately", detail: "A short mood check shows more, and what might help.", urgent: false), priority: 46))
        }
        if mind.today == nil {
            items.append(TodayItem(id: "mind-mood", kind: .mind(title: "How are you feeling today?", detail: "One tap. Your mood log shows what lifts it.", urgent: false), priority: 68))
        } else {
            // Logged: it's one of the day's done things, so the ring's total doesn't shrink when it's ticked off
            // (18 Dec: "1 of 15" became "1 of 14").
            done += 1
        }

        // One test that's overdue or missing for a condition in your profile.
        if let insight = profile.insights.first(where: { $0.id.hasPrefix("you-stale-") || $0.id.hasPrefix("you-untested-") }) {
            items.append(TodayItem(id: insight.id, kind: .alert(insight), priority: 60))
        }

        // Finish the profile, while it's under half done.
        if person.answered * 2 < person.checklist.count {
            items.append(TodayItem(id: "profile", kind: .profile(answered: person.answered, total: person.checklist.count), priority: 80))
        }

        var all = items.sorted { $0.priority < $1.priority }
        if all.isEmpty { all.append(TodayItem(id: "all-done", kind: .allDone(done: done), priority: 90)) }
        return Day(items: all, left: items.count, done: done)
    }
}

// MARK: - Carousel

/// Home's "Today": a paged carousel of what's left to do, as many cards as there
/// are things, each done right on the card where it's one tap (a dose, a rating,
/// done or not) or opening its screen where it needs more (a workout, a
/// challenge log, a connection). When nothing's left, one "All done" card.
struct TodayCarousel: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let day: TodayPlanner.Day
    var onOpenWorkout: (String, Date) -> Void = { _, _ in }
    var onOpenChallenge: (PersonalChallenge) -> Void = { _ in }
    var onOpenHealthProfile: () -> Void = {}
    var onOpenMedicines: () -> Void = {}
    var onOpenGoals: () -> Void = {}
    var onOpenWomensHealth: () -> Void = {}
    var onOpenMensHealth: () -> Void = {}
    /// The height to fill (the Today screen gives it the rest of the screen): the cards grow to it.
    var fillHeight: CGFloat? = nil
    /// The "TODAY · 3 to do" line over the arc; the Today screen has its own title.
    var showsHeader = true
    /// Filling the screen: the cards are tall, so their type is set larger.
    private var large: Bool { fillHeight != nil }

    @Environment(\.modelContext) private var context
    @Environment(\.openProfile) private var openProfile
    @Environment(\.openMind) private var openMind
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var finishing: [String: String] = [:]
    @State private var successes = 0
    /// The arc's spring and clock (Construct's card arc).
    @State private var arc = ArcMotion()
    @State private var width: CGFloat = 0
    /// Each card's own height at the arc's card width: every card takes the tallest, never cut short.
    @State private var heights: [String: CGFloat] = [:]
    /// Cards put away on Home (a check alert marked seen) until the list refreshes.
    @State private var hidden: Set<String> = []

    /// The day's cards, less any put away; "All done" when that empties it.
    private var items: [TodayItem] {
        let shown = day.items.filter { !hidden.contains($0.id) }
        return shown.isEmpty ? [TodayItem(id: "all-done", kind: .allDone(done: day.done), priority: 90)] : shown
    }

    var body: some View {
        let list = items
        // Filling the screen, the cards are wider and as tall as the room left (less the lift, the room for
        // shadows and the bar under them).
        let cardWidth = max(170, (width * (fillHeight == nil ? 0.56 : 0.74)).rounded())
        // Typed apart: as one literal chain it's too slow for the type checker.
        let chrome: CGFloat = 12 + 30 + 24 + 28
        let room: CGFloat = fillHeight.map { (height: CGFloat) -> CGFloat in (height - chrome) / 1.05 } ?? 0
        let cardHeight = max(cardWidth * 1.45, room, list.compactMap { heights[$0.id] }.max() ?? 0)
        VStack(alignment: .leading, spacing: 12) {
            if showsHeader {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow("Today")
                Spacer()
                Text(summary)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 4)
            }

            // Construct's card arc: the cards stand on the inside of a ring, the middle one highest, the side
            // ones leaning in, streaks of light behind. Turn it sideways, tap a side card, or use the arrows.
            CardArcStage(
                motion: arc,
                ids: list.map(\.id),
                cardWidth: cardWidth,
                cardHeight: cardHeight,
                colors: [Theme.Card.myHealth, Theme.Card.prescriptions, Theme.Card.metrics, Theme.Card.labs, Theme.Card.symptoms, Theme.Card.medicines, Theme.Metric.yellow]
            ) { i in
                card(list[i])
            }
            .padding(.horizontal, -24)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .background(alignment: .top) {
                // Measures each card at the arc's width, out of sight.
                ZStack {
                    ForEach(list) { item in
                        card(item)
                            .frame(width: cardWidth)
                            .fixedSize(horizontal: false, vertical: true)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[item.id] = $0 }
                    }
                }
                .hidden()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }

            if list.count > 1 {
                // Its own view, so only the bar (not the whole carousel) follows the arc as it turns.
                TodayArcBar(arc: arc, faces: list.map { item in
                    let look = face(item)
                    return TodayArcBar.Face(id: item.id, title: look.title, color: look.color)
                })
            }
        }
        .onAppear {
            arc.reduced = reduced
            arc.fit(count: list.count)
            arc.start()
        }
        .onDisappear { arc.stop() }
        .onScrollVisibilityChange(threshold: 0.05) { visible in
            if visible { arc.start() } else { arc.stop() }
        }
        .onChange(of: list.count) { _, n in arc.fit(count: n) }
        .animation(.snappy(duration: 0.4), value: items.map(\.id))
        .sensoryFeedback(.success, trigger: successes)
    }

    private var summary: String {
        let left = items.filter { item in
            if case .allDone = item.kind { return false }
            return true
        }.count
        if left == 0 { return day.done > 0 ? "\(day.done) done" : "Nothing due" }
        return day.done > 0 ? "\(left) left · \(day.done) done" : "\(left) to do"
    }

    // MARK: Cards

    /// What the bar under the arc says for a card, and its colour.
    private func face(_ item: TodayItem) -> (title: String, color: Color) {
        switch item.kind {
        case let .dose(medication, _): ("\(medication.name) · medicine", Theme.Card.medicines)
        case let .workout(_, session): ("\(session.title) · workout", Theme.Card.symptoms)
        case let .challenge(challenge): ("\(challenge.title) · challenge", ChallengeStyle.accent(challenge.gradientIndex))
        case let .checkIn(goal, _): ("\(goal.area.title) · check-in", Theme.Depth.palette[(TrackArea.allCases.firstIndex(of: goal.area) ?? 0) % Theme.Depth.palette.count].base)
        case let .alert(insight): (insight.id.hasPrefix("you-allergy-") ? "Check before taking" : "Health Profile", insight.id.hasPrefix("you-allergy-") ? Theme.Metric.red : Theme.Card.labs)
        case let .checkAlert(goal, _): ("Check went off · \(goal.area.title)", Theme.Metric.orange)
        case .bodyLog, .pregnancyVisit: ("Women's health", CyclePhase.menstrual.color)
        case .screening: ("Screening due", (photoTheme?.tone ?? Sky.labs.eyebrow))
        case .mensLog, .menScreening: ("Men's health", MenStyle.accent)
        case let .mind(_, _, urgent): ("Mind", urgent ? Theme.Metric.red : MindStyle.accent)
        case .profile: ("Your profile", Theme.Card.myHealth)
        case .allDone: ("All done", Theme.good)
        }
    }

    @ViewBuilder
    private func card(_ item: TodayItem) -> some View {
        switch item.kind {
        case let .dose(medication, minute):
            doseCard(item, medication: medication, minute: minute)
        case let .workout(plan, session):
            shell(item, tint: Theme.Depth.symptoms, eyebrow: "Workout · Week \(plan.week)", symbol: session.kind.symbol,
                  title: session.title, detail: "\(session.minutes) min · \(session.focus)") {
                wide("Start workout", symbol: "play.fill", tint: Theme.Depth.symptoms) { onOpenWorkout(session.id, .now) }
            }
        case let .challenge(challenge):
            let tint = DepthTint(base: ChallengeStyle.accent(challenge.gradientIndex), light: ChallengeStyle.accent(challenge.gradientIndex).opacity(0.7))
            shell(item, tint: tint, eyebrow: "Challenge · Day \(max(1, challenge.elapsedDays)) of \(challenge.goalDays)", symbol: "flame.fill",
                  title: challenge.title, detail: challenge.streak > 0 ? "Log today to make your streak \(challenge.streak + 1)" : "Log today to start your streak") {
                wide("Log today", symbol: "checkmark", tint: tint) { onOpenChallenge(challenge) }
            }
        case let .checkIn(goal, checkIn):
            let tint = Theme.Depth.palette[(TrackArea.allCases.firstIndex(of: goal.area) ?? 0) % Theme.Depth.palette.count]
            shell(item, tint: tint, eyebrow: "\(goal.kind.singular) · \(goal.area.title)", symbol: goal.area.symbol,
                  title: checkIn.question, detail: goal.text) {
                switch checkIn {
                case .rating:
                    rating(item, goal: goal, tint: tint)
                case .done:
                    VStack(spacing: 8) {
                        wide("Done", symbol: "checkmark", tint: tint) { finish(item, "Logged") { log(goal, value: 1) } }
                        quiet("Not today") { finish(item, "Noted") { log(goal, value: 0) } }
                    }
                }
            }
        case let .alert(insight):
            let allergy = insight.id.hasPrefix("you-allergy-")
            shell(item, tint: allergy ? DepthTint(base: Theme.Metric.red, light: Color(hex: 0xF29A9A)) : Theme.Depth.labs,
                  eyebrow: allergy ? "Check before taking" : "Health Profile", symbol: allergy ? "exclamationmark.triangle.fill" : "testtube.2",
                  title: insight.title, detail: nil) {
                wide("See why", symbol: "arrow.right", tint: allergy ? DepthTint(base: Theme.Metric.red, light: Theme.Metric.red) : Theme.Depth.labs, action: onOpenHealthProfile)
            }
        case let .allDone(done):
            allDone(done: done)
        case let .checkAlert(goal, status):
            let tint = DepthTint(base: Theme.Metric.orange, light: Color(hex: 0xF5A97F))
            shell(item, tint: tint, eyebrow: "Check went off · \(goal.area.title)", symbol: "bell.badge.fill",
                  title: status.headline, detail: "\(status.detail)\nYour check: \(goal.text)") {
                HStack(spacing: 8) {
                    wide("Got it", symbol: "checkmark", tint: tint) {
                        finish(item, "Seen") {
                            CheckEngine.dismiss(goal)
                            hidden.insert(item.id)
                        }
                    }
                    quiet("See check", action: onOpenGoals)
                }
            }
        case let .bodyLog(title, detail):
            let rose = DepthTint(base: CyclePhase.menstrual.color, light: Color(hex: 0xF4A7B9))
            shell(item, tint: rose, eyebrow: "Women's health", symbol: "drop.fill", title: title, detail: detail) {
                wide("Log it", symbol: "plus", tint: rose, action: onOpenWomensHealth)
            }
        case let .pregnancyVisit(visit):
            let rose = DepthTint(base: CyclePhase.menstrual.color, light: Color(hex: 0xF4A7B9))
            shell(item, tint: rose, eyebrow: "Pregnancy · weeks \(visit.weeks.lowerBound)–\(visit.weeks.upperBound)", symbol: "stethoscope", title: visit.title, detail: visit.detail) {
                wide("See your checklist", symbol: "checklist", tint: rose, action: onOpenWomensHealth)
            }
        case let .screening(screening):
            let rose = DepthTint(base: (photoTheme?.tone ?? Sky.labs.eyebrow), light: Theme.Card.labs)
            shell(item, tint: rose, eyebrow: "Screening due", symbol: "checklist", title: screening.title, detail: screening.detail) {
                wide("Open Women's Health", symbol: "arrow.right", tint: rose, action: onOpenWomensHealth)
            }
        case let .mensLog(kind, title, detail):
            let blue = DepthTint(base: MenStyle.accent, light: MenStyle.light)
            shell(item, tint: blue, eyebrow: "Men's health", symbol: kind.symbol, title: title, detail: detail) {
                wide(kind == .mood ? "Check in" : kind == .prostate ? "Take it" : "Log it", symbol: "plus", tint: blue, action: onOpenMensHealth)
            }
        case let .menScreening(screening):
            let blue = DepthTint(base: MenStyle.accent, light: MenStyle.light)
            shell(item, tint: blue, eyebrow: "Screening due", symbol: "checklist", title: screening.title, detail: screening.detail) {
                wide("Open Men's Health", symbol: "arrow.right", tint: blue, action: onOpenMensHealth)
            }
        case let .mind(title, detail, urgent):
            let teal = urgent ? DepthTint(base: Theme.Metric.red, light: Color(hex: 0xF08A8A)) : DepthTint(base: MindStyle.accent, light: MindStyle.light)
            shell(item, tint: teal, eyebrow: "Mind", symbol: urgent ? "phone.fill" : "leaf.fill", title: title, detail: detail) {
                wide(urgent ? "Get support" : "Open", symbol: "arrow.right", tint: teal) { openMind() }
            }
        case let .profile(answered, total):
            shell(item, tint: Theme.Depth.myHealth, eyebrow: "Your profile · \(answered) of \(total)", symbol: "person.crop.circle.badge.plus",
                  title: "Tell us a bit more about you", detail: "Add conditions, allergies and sleep times so your plans fit you.") {
                wide("Finish profile", symbol: "arrow.right", tint: Theme.Depth.myHealth) { openProfile() }
            }
        }
    }

    private func doseCard(_ item: TodayItem, medication: Medication, minute: Int) -> some View {
        let calendar = VeyaHealth.Day.calendar
        let now = calendar.component(.hour, from: .now) * 60 + calendar.component(.minute, from: .now)
        let late = now - minute
        let when = late > 0 ? (late >= 60 ? "\(late / 60)h \(late % 60)m late" : "\(late) min late") : (late == 0 ? "Due now" : "At \(MedicationText.time(minute))")
        return shell(item, tint: Theme.Depth.medicines, eyebrow: "Medicine · \(when)", symbol: medication.form.symbol,
                     title: "\(medication.name) \(medication.doseText)", detail: medication.food == .any ? medication.scheduleText : "\(medication.scheduleText) · \(medication.food.title)") {
            VStack(spacing: 8) {
                wide("Taken", symbol: "checkmark", tint: Theme.Depth.medicines) { finish(item, "Taken") { take(medication, minute: minute) } }
                quiet("Skip") { finish(item, "Skipped") { skip(medication, minute: minute) } }
            }
        }
    }

    /// The card: a depth card in the item's colour with an eyebrow, an icon, the
    /// title and detail, and the action along the bottom. A tick covers it for a
    /// moment once it's done.
    private func shell<Actions: View>(_ item: TodayItem, tint: DepthTint, eyebrow: String, symbol: String, title: String, detail: String?, @ViewBuilder actions: () -> Actions) -> some View {
        // On the full-screen Today the card is tall, so everything on it is set larger to use it: the eyebrow
        // in `subtext`, a 56pt icon, the title in `heading`, the line in `button`, roomier gaps.
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                Text(eyebrow.uppercased())
                    .font(large ? Typography.subtext : Typography.eyebrow)
                    .tracking(large ? 1.6 : 1.2)
                    .opacity(0.8)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                // A white disc with the glyph in the card's colour, clear on any card.
                Image(systemName: symbol)
                    .font(large ? Typography.button : Typography.subtext)
                    .foregroundStyle(tint.base)
                    .frame(width: large ? 56 : 38, height: large ? 56 : 38)
                    .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.92)), in: Circle())
            }
            Text(title)
                .font(large ? Typography.heading : Typography.cardTitle)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, large ? 20 : 2)
            if let detail {
                Text(detail)
                    .font(large ? Typography.button : Typography.caption)
                    .opacity(0.85)
                    .lineSpacing(large ? 3 : 0)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, large ? 14 : 4)
            }
            Spacer(minLength: large ? 24 : 10)
            actions()
        }
        .foregroundStyle(photoTheme?.cream ?? .white)
        // A soft shadow under the words (as the design's), so white reads on the light ends of a card.
        .shadow(color: .black.opacity(0.22), radius: 4, y: 1)
        .padding(large ? 26 : 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // The arc's dot screen sits between the card's colour and its words.
        .modifier(TodayCardFace(tint: tint))
        .overlay {
            if let label = finishing[item.id] {
                ZStack {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(Theme.good)
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 44, weight: .semibold))
                            .symbolEffect(.bounce, value: label)
                        Text(label)
                            .font(Typography.button)
                    }
                    .foregroundStyle(.white)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func wide(_ title: String, symbol: String, tint: DepthTint, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(large ? Typography.button : Typography.subtext)
                .foregroundStyle(tint.base)
                .frame(maxWidth: .infinity)
                .frame(height: large ? 56 : 46)
                .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white), in: Capsule())
        }
        .buttonStyle(CardButtonStyle())
    }

    private func quiet(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // Full width under the main button: the two stack, one above the other, never side by side.
            Text(title)
                .font(large ? Typography.button : Typography.subtext)
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity)
                .frame(height: large ? 56 : 46)
                .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.2)), in: Capsule())
        }
        .buttonStyle(CardButtonStyle())
    }

    /// 1 to 5, low to great.
    private func rating(_ item: TodayItem, goal: PersonalGoal, tint: DepthTint) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                ForEach(1...5, id: \.self) { value in
                    Button {
                        finish(item, "Logged \(value) of 5") { log(goal, value: Double(value)) }
                    } label: {
                        Text("\(value)")
                            .font(Typography.button)
                            .foregroundStyle(tint.base)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .background(.white.opacity(0.5 + Double(value) * 0.1), in: Circle())
                    }
                    .buttonStyle(CardButtonStyle())
                    .accessibilityLabel("\(value) of 5")
                }
            }
            HStack {
                Text("Low")
                Spacer()
                Text("Great")
            }
            .font(Typography.caption)
            .opacity(0.75)
            .padding(.horizontal, 6)
            .accessibilityHidden(true)
        }
    }

    private func allDone(done: Int) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: large ? 72 : 46, weight: .semibold))
                .symbolEffect(.bounce, value: done)
            Text(done > 0 ? "All done for today" : "Nothing due today")
                .font(large ? Typography.heading : Typography.cardTitle)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text(done > 0 ? "\(done) thing\(done == 1 ? "" : "s") logged. See you tomorrow." : "Medicines, workouts, challenges and goal check-ins show up here when they're due.")
                .font(large ? Typography.button : Typography.caption)
                .opacity(0.85)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(photoTheme?.cream ?? .white)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(TodayCardFace(tint: DepthTint(base: Theme.good, light: Color(hex: 0x8FD79B))))
    }

    // MARK: Doing

    /// Shows the tick on the card, then does it, and the card leaves the carousel.
    private func finish(_ item: TodayItem, _ label: String, _ change: @escaping () -> Void) {
        guard finishing[item.id] == nil else { return }
        withAnimation(.snappy(duration: 0.25)) { finishing[item.id] = label }
        successes += 1
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(.snappy(duration: 0.4)) {
                change()
                try? context.save()
            }
            finishing[item.id] = nil
        }
    }

    private func take(_ medication: Medication, minute: Int) {
        if let log = medication.log(at: minute, on: Day.today) {
            log.takenAt = .now
            log.skipped = false
        } else {
            let log = DoseLog(day: Day.today, minute: minute, takenAt: .now, skipped: false)
            log.medication = medication
            context.insert(log)
        }
    }

    private func skip(_ medication: Medication, minute: Int) {
        if let log = medication.log(at: minute, on: Day.today) {
            log.takenAt = nil
            log.skipped = true
        } else {
            let log = DoseLog(day: Day.today, minute: minute, takenAt: nil, skipped: true)
            log.medication = medication
            context.insert(log)
        }
    }

    private func log(_ goal: PersonalGoal, value: Double) {
        if let existing = goal.log(on: Day.today) {
            existing.value = value
            existing.loggedAt = .now
        } else {
            let entry = GoalLog(day: Day.today, value: value)
            entry.goal = goal
            context.insert(entry)
        }
    }
}

/// The bar under Today's arc: it reads which card is in the middle.
private struct TodayArcBar: View {
    struct Face {
        let id: String
        let title: String
        let color: Color
    }

    let arc: ArcMotion
    let faces: [Face]

    var body: some View {
        let face = faces.indices.contains(arc.centre) ? faces[arc.centre] : faces[0]
        CardArcBar(
            title: face.title,
            color: face.color,
            id: face.id,
            canTurn: faces.count > 1,
            onPrevious: { arc.go(-1); BoardSound.arcTick() },
            onNext: { arc.go(1); BoardSound.arcTick() }
        )
    }
}

/// A Today card's face: on a photograph the same smoked glass and lip as Home's health cards (5 Dec; it was the
/// arc's dot screen on a colour), off it the depth card in the item's colour under the dot screen.
private struct TodayCardFace: ViewModifier {
    let tint: DepthTint
    @Environment(\.photoTheme) private var photo

    func body(content: Content) -> some View {
        if photo != nil {
            content
                .photoGlass(radius: 28)
                .keyFace(edge: PhotoGlass.lip, radius: 28, hollow: true)
        } else {
            content
                .background { ArcHalftoneBackground(radius: 28) }
                .adaptiveDepthCard(tint, radius: 28)
        }
    }
}
