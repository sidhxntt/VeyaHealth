import Inject
import SwiftData
import SwiftUI
import UserNotifications

/// Where a row on Today at a glance goes. `ContentView` turns it into a route.
enum GlanceDestination {
    case metrics(MetricsTab)
    case medicines
    case workoutSession(String, Date)
    case workoutPlan
    case goals
    case challenge(PersonalChallenge)
    case challenges
    case symptoms
    case addSymptom
    case note(PersistentIdentifier)
    case labs
    case prescriptions
    case healthProfile
}

/// Today at a glance, from the Today button on Home: everything about today in
/// one page, grouped (body, medicines, workout, goals and checks, challenges,
/// symptoms, records, Health Profile, reminders still to come). Every row opens
/// its own screen. See DESIGN.md › Home › Today at a glance.
struct TodayGlanceView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    var onOpen: (GlanceDestination) -> Void = { _ in }

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query(sort: \MedicalDocument.createdAt, order: .reverse) private var documents: [MedicalDocument]
    @Query(sort: \Medication.createdAt) private var medications: [Medication]
    @Query(sort: \PersonalGoal.createdAt) private var goals: [PersonalGoal]
    @Query(sort: \PersonalChallenge.createdAt, order: .reverse) private var challenges: [PersonalChallenge]
    @Query(sort: \WorkoutPlan.createdAt, order: .reverse) private var plans: [WorkoutPlan]
    @Query private var doseLogs: [DoseLog]
    @Query private var goalLogs: [GoalLog]
    @Query private var workoutLogs: [WorkoutLog]
    @Query private var challengeLogs: [ChallengeLog]
    private let profileWatch = ProfileWatch()

    @State private var reminders: [Reminder] = []
    @State private var appeared = false
    /// Which section the chips show: "all", or a section's id.
    @State private var filter = "all"

    private var calendar: Calendar { Day.calendar }

    // MARK: Rows

    /// The rows in a section that are really there (not standing in for an empty list).
    static func real(_ section: GlanceSection) -> Int { section.rows.filter { !$0.filler }.count }

    /// A chip's number: none for zero.
    static func shown(_ count: Int) -> Int? { count > 0 ? count : nil }

    enum Mark { case done, todo, late, alert, info }

    struct Row: Identifiable {
        let id: String
        let symbol: String
        let title: String
        let value: String
        var mark: Mark = .info
        let open: GlanceDestination
        /// Stands in for an empty list ("No challenge running", "Add a note"): shown, but not counted.
        var filler = false
    }

    struct GlanceSection: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let tint: Color
        let status: String
        let rows: [Row]
    }

    struct Reminder: Identifiable {
        let id: String
        let date: Date
        let title: String
        let kind: Kind
        enum Kind { case medicine, challenge(String), note }
    }

    // MARK: Body

    var body: some View {
        let _ = profileWatch.stamp
        let _ = (doseLogs.count, goalLogs.count, workoutLogs.count, challengeLogs.count)
        let profile = CrossProfile.build(notes: notes, documents: documents)
        let day = TodayPlanner.build(medications: medications, plan: plans.first, challenges: challenges, goals: goals, profile: profile, person: .current, notes: notes, documents: documents)
        let sections = buildSections(profile: profile)

        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "arrow.left")
                        .font(Typography.button)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Spacer()
                ScoreAvatar()
            }
            .padding(.horizontal, ScreenLayout.margin)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow(HomeView.dayLine(.now), color: (photoTheme?.tone ?? Sky.dusk.eyebrow))
                    Text("Today at a glance")
                        .font(Typography.heading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                        .accessibilityAddTraits(.isHeader)

                    hero(day: day, profile: profile)
                        .padding(.top, 20)

                    // The ink-drop chips, as on Lab Reports and Prescriptions: All, then every section on the
                    // page (Body, Medicines, Workout, Goals and checks, Challenges, Symptoms, Records, Health
                    // Profile, Still to come… whichever there are today), each with its icon, its colour and
                    // how many rows it has. The drop takes the section's colour.
                    let chosen = sections.contains { $0.id == filter } ? filter : "all"
                    GlideChips(
                        // A number only when the list has something in it: rows standing in for an empty list
                        // ("No challenge running") aren't counted, and an empty list shows no number at all.
                        chips: [GlideChips.Chip(id: "all", title: "All", symbol: "square.stack.fill", count: Self.shown(sections.reduce(0) { $0 + Self.real($1) }), color: (photoTheme?.cream ?? Theme.ink))]
                            + sections.map { GlideChips.Chip(id: $0.id, title: $0.title, symbol: $0.symbol, count: Self.shown(Self.real($0)), color: $0.tint) },
                        selection: Binding(get: { chosen }, set: { filter = $0 })
                    )
                    .padding(.top, 18)

                    let shown = chosen == "all" ? sections : sections.filter { $0.id == chosen }
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, section in
                        sectionCard(section)
                            .padding(.top, 14)
                            .opacity(appeared ? 1 : 0)
                            .offset(y: appeared ? 0 : 16)
                            .animation(.spring(duration: 0.5, bounce: 0.2).delay(0.04 * Double(index)), value: appeared)
                    }

                    Text("Sleep, steps and heart rate are sample data until Apple Health is connected.")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 18)
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
        }
        .skyBackground(.dusk)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .onAppear { appeared = true }
        .task { await loadReminders() }
        .enableInjection()
    }

    // MARK: Hero

    /// Done against left today, as a ring, with counts.
    private func hero(day: TodayPlanner.Day, profile: CrossProfile) -> some View {
        let total = day.left + day.done
        let progress = total == 0 ? 1 : Double(day.done) / Double(total)
        return HStack(spacing: 18) {
            ZStack {
                ProgressRing(progress: progress, lineWidth: 10, color: Theme.good, track: Theme.good.opacity(0.14), delay: 0.15)
                VStack(spacing: 0) {
                    Text("\(day.done)")
                        .font(Typography.numeral(34))
                    Text("of \(total)")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
            }
            .frame(width: 100, height: 100)
            VStack(alignment: .leading, spacing: 6) {
                Text(day.left == 0 ? (total == 0 ? "Nothing due today" : "All done for today") : "\(day.left) left to do")
                    .font(Typography.cardTitle)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Doses, your workout, challenge logs and goal check-ins. Health score \(profile.score), \(profile.band.lowercased()).")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .adaptiveGlass(radius: 28)
        .accessibilityElement(children: .combine)
    }

    // MARK: Sections

    private func sectionCard(_ section: GlanceSection) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: section.symbol)
                    .font(Typography.caption)
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(section.tint, in: Circle())
                // The title keeps its line; a long status wraps inside its own pill ("Goals and checks" broke in two
                // beside "0 of 5 checked in", 18 Dec).
                Text(section.title)
                    .font(Typography.button)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                Spacer(minLength: 8)
                Text(section.status)
                    .font(Typography.caption)
                    .foregroundStyle(section.tint)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(section.tint.opacity(0.12), in: Capsule())
            }
            .padding(.bottom, 6)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            ForEach(Array(section.rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 {
                    Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06)).padding(.leading, 40)
                }
                rowView(row, tint: section.tint)
            }
        }
        .padding(16)
        .adaptiveGlass(radius: 24, shadow: false)
    }

    private func rowView(_ row: Row, tint: Color) -> some View {
        Button { onOpen(row.open) } label: {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: row.symbol)
                    .font(Typography.caption)
                    .foregroundStyle(tint)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title)
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    Text(row.value)
                        .font(Typography.caption)
                        .foregroundStyle(row.mark == .late ? Theme.Metric.orange : row.mark == .alert ? Theme.Metric.red : (photoTheme?.soft ?? Theme.subtle))
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                markView(row.mark)
                Image(systemName: "chevron.right")
                    .font(Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle).opacity(0.6))
            }
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func markView(_ mark: Mark) -> some View {
        switch mark {
        case .done:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good)
                .accessibilityLabel("Done")
        case .todo:
            Image(systemName: "circle").foregroundStyle((photoTheme?.soft ?? Theme.subtle).opacity(0.6))
                .accessibilityLabel("To do")
        case .late:
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.Metric.orange)
                .accessibilityLabel("Late")
        case .alert:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.Metric.red)
                .accessibilityLabel("Needs attention")
        case .info:
            EmptyView()
        }
    }

    // MARK: Building

    private func buildSections(profile: CrossProfile) -> [GlanceSection] {
        // Challenges first, so its chip comes straight after All (and its card leads the page).
        [challengesSection(), bodySection(), medicines(), workout(), goalsSection(), symptoms(), records(), healthProfile(profile), comingUp()].compactMap { $0 }
    }

    private var today: Date { calendar.startOfDay(for: .now) }
    private var minuteNow: Int { calendar.component(.hour, from: .now) * 60 + calendar.component(.minute, from: .now) }
    private func hours(_ value: Double) -> String { HealthProfileEngine.hours(value) }
    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
    private func mean(_ values: [Double]) -> Double { values.reduce(0, +) / Double(max(values.count, 1)) }

    private func bodySection() -> GlanceSection {
        let now = SampleDaily.values(for: today)
        let before = (1...14).compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }.map { SampleDaily.values(for: $0) }
        let usualSleep = mean(before.map(\.sleep))
        let usualHeart = mean(before.map(\.restingHeartRate))
        let steps = Int(now.steps)
        let energy = MetricsSample.activity.first { $0.name.hasPrefix("Active") }?.progress ?? 0
        let exercise = MetricsSample.activity.first { $0.name.hasPrefix("Exercise") }?.progress ?? 0
        let sleepRing = min(1, MetricsSample.sleep.achieved)
        func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
        let heartDiff = Int((now.restingHeartRate - usualHeart).rounded())
        let metrics = MetricsData.shared
        let status = metrics.isReal ? "Apple Health" : metrics.isSample ? "Sample data, not yours" : "Connect Apple Health"
        // Nothing read yet: one row that says so, rather than five rows of zeros.
        guard metrics.hasData || MetricsSample.hasAnything else {
            return GlanceSection(id: "body", title: "Body", symbol: "waveform.path.ecg", tint: Theme.Card.metrics, status: status, rows: [
                Row(id: "connect", symbol: "heart.text.square", title: "Sleep, steps and heart rate",
                    value: "Connect Apple Health in Daily Metrics to see them here", open: .metrics(.overview)),
            ])
        }
        return GlanceSection(id: "body", title: "Body", symbol: "waveform.path.ecg", tint: Theme.Card.metrics, status: status, rows: [
            Row(id: "sleep", symbol: "moon.zzz.fill", title: "Sleep last night", value: "\(hours(now.sleep)) · usual \(hours(usualSleep))", mark: now.sleep >= 7 ? .done : .info, open: .metrics(.sleep)),
            Row(id: "steps", symbol: "figure.walk", title: "Steps", value: "\(steps.formatted()) of \(Int(HealthProfileEngine.stepGoal).formatted())", mark: steps >= Int(HealthProfileEngine.stepGoal) ? .done : .todo, open: .metrics(.activity)),
            Row(id: "active", symbol: "flame.fill", title: "Active energy and exercise", value: "\(percent(energy)) and \(percent(exercise)) of your goals", open: .metrics(.activity)),
            Row(id: "heart", symbol: "heart.fill", title: "Resting heart rate", value: "\(Int(now.restingHeartRate)) bpm · \(heartDiff == 0 ? "same as usual" : "\(abs(heartDiff)) \(heartDiff > 0 ? "above" : "below") usual")", mark: heartDiff >= 8 && metrics.isReal ? .late : .info, open: .metrics(.vitals)),
            Row(id: "rings", symbol: "circle.circle", title: "Your rings", value: "Sleep \(percent(sleepRing)) · Move \(percent(energy)) · Exercise \(percent(exercise))", open: .metrics(.overview)),
        ])
    }

    private func medicines() -> GlanceSection {
        var rows: [Row] = []
        var due = 0, taken = 0
        for medication in medications where medication.schedule != .asNeeded && medication.isDue(on: Day.today) {
            for minute in medication.dueTimes(on: Day.today).sorted() {
                due += 1
                let log = medication.log(at: minute, on: Day.today)
                let mark: Mark
                let value: String
                if let at = log?.takenAt {
                    taken += 1
                    mark = .done
                    value = "Taken at \(time(at))"
                } else if log?.skipped == true {
                    mark = .info
                    value = "Skipped · was due \(MedicationText.time(minute))"
                } else if minute < minuteNow {
                    mark = .late
                    value = "Late · due \(MedicationText.time(minute))"
                } else {
                    mark = .todo
                    value = "Due \(MedicationText.time(minute))"
                }
                rows.append(Row(id: "dose-\(medication.reminderID)-\(minute)", symbol: medication.form.symbol, title: "\(medication.name) \(medication.doseText)", value: value, mark: mark, open: .medicines))
            }
        }
        for medication in medications where medication.schedule == .asNeeded && medication.isActive {
            let takenToday = medication.logs.filter { Day.isToday($0.day) && $0.takenAt != nil }
            if !takenToday.isEmpty {
                rows.append(Row(id: "asneeded-\(medication.reminderID)", symbol: medication.form.symbol, title: "\(medication.name) (as needed)", value: "Taken \(takenToday.count)× · last at \(time(takenToday.compactMap(\.takenAt).max() ?? .now))", mark: .done, open: .medicines))
            }
        }
        if rows.isEmpty {
            rows.append(Row(id: "no-meds", symbol: "pills", title: medications.isEmpty ? "No medicines added" : "No doses due today", value: medications.isEmpty ? "Add them to get reminders" : "Nothing scheduled", open: .medicines, filler: true))
        }
        return GlanceSection(id: "medicines", title: "Medicines", symbol: "pills.fill", tint: Theme.Card.medicines, status: due == 0 ? "None due" : "\(taken) of \(due) taken", rows: rows)
    }

    private func workout() -> GlanceSection {
        guard let plan = plans.first else {
            return GlanceSection(id: "workout", title: "Workout", symbol: "dumbbell.fill", tint: Theme.Card.symptoms, status: "No plan", rows: [
                Row(id: "no-plan", symbol: "plus.circle", title: "No workout plan yet", value: "Build one around your profile", open: .workoutPlan, filler: true),
            ])
        }
        var rows: [Row] = []
        let status: String
        if let session = plan.session(on: Day.today) {
            let done = plan.log(for: session, on: Day.today)?.done == true
            status = done ? "Done" : "To do"
            rows.append(Row(id: "session", symbol: session.kind.symbol, title: session.title, value: "\(session.minutes) min · \(done ? "done" : "not started")", mark: done ? .done : .todo, open: .workoutSession(session.id, .now)))
        } else {
            status = "Rest day"
            rows.append(Row(id: "rest", symbol: "bed.double.fill", title: "Rest day", value: "No session planned today", open: .workoutPlan, filler: true))
        }
        let perWeek = plan.content.sessions.count
        rows.append(Row(id: "week", symbol: "calendar", title: "This week", value: "\(plan.doneThisWeek) of \(perWeek) workouts · week \(plan.week)", mark: plan.doneThisWeek >= perWeek ? .done : .info, open: .workoutPlan))
        return GlanceSection(id: "workout", title: "Workout", symbol: "dumbbell.fill", tint: Theme.Card.symptoms, status: status, rows: rows)
    }

    private func goalsSection() -> GlanceSection {
        let now = SampleDaily.values(for: today)
        var rows: [Row] = []
        var checkIns = 0, checkedIn = 0
        for goal in goals where goal.kind == .goal {
            if let checkIn = goal.checkIn {
                checkIns += 1
                if let log = goal.log(on: Day.today) {
                    checkedIn += 1
                    let answer: String
                    switch checkIn {
                    case .rating: answer = "You said \(Int(log.value)) of 5"
                    case .done: answer = log.value >= 1 ? "Done" : "Not today"
                    }
                    rows.append(Row(id: "goal-\(goal.persistentModelID.hashValue)", symbol: goal.area.symbol, title: goal.text, value: answer, mark: .done, open: .goals))
                } else {
                    rows.append(Row(id: "goal-\(goal.persistentModelID.hashValue)", symbol: goal.area.symbol, title: goal.text, value: "\(checkIn.question) Not yet", mark: .todo, open: .goals))
                }
                continue
            }
            // Followed from records. The watch's numbers only when they're this person's own: the samples aren't
            // "Today: 7h 0m of sleep" (18 Dec), they say what the checks under them say.
            let own = MetricsData.shared.isReal
            let unread = own ? "Nothing read yet today" : "Needs Apple Health"
            let value: String? = switch goal.area {
            case .sleep: own && now.sleep > 0 ? "Today: \(hours(now.sleep)) of sleep" : unread
            case .restingHeartRate: own && now.restingHeartRate > 0 ? "Today: \(Int(now.restingHeartRate)) bpm" : unread
            case .fatigue: goal.text.lowercased().contains("sleep") ? (own && now.sleep > 0 ? "Today: \(hours(now.sleep)) of sleep" : unread) : nil
            case .fatLoss, .weightGain, .bodyRecomposition, .leanBulking, .endurance, .cardio:
                goal.text.lowercased().contains("steps") ? (own && now.steps > 0 ? "Today: \(Int(now.steps).formatted()) steps" : unread) : nil
            case .medicationTiming: "Follows your doses"
            case .symptoms, .labs: nil
            case .mind: goal.text.lowercased().contains("mood") ? MindCache.summary.today.map { "Today: \(MindStyle.words[min(max(Int($0.values.first ?? 3) - 1, 0), 4)].lowercased())" } ?? "Not logged today" : nil
            case .mensHealth: goal.text.lowercased().contains("blood pressure") ? MensCache.summary.latest.map { "Last: \($0.systolic)/\($0.diastolic)" } : nil
            case .womensHealth: goal.text.lowercased().contains("period") || goal.text.lowercased().contains("cycle") ? CycleCache.summary.cycleDay.map { "Cycle day \($0)" } : nil
            }
            if let value {
                rows.append(Row(id: "goal-\(goal.persistentModelID.hashValue)", symbol: goal.area.symbol, title: goal.text, value: value, open: .goals))
            }
        }
        let records = CheckEngine.Records(notes: notes, documents: documents, medications: medications, plan: plans.first, goals: goals)
        for check in goals where check.kind == .check {
            let status = CheckEngine.status(for: check, records: records)
            let mark: Mark = switch status.state {
            case .triggered: .alert
            case .clear: .done
            case .reminder, .unsupported: .info
            }
            rows.append(Row(id: "check-\(CheckEngine.key(check))", symbol: status.state == .triggered ? "bell.badge.fill" : "bell.fill", title: check.text, value: status.state == .clear ? "All clear · \(status.detail)" : status.headline, mark: mark, open: .goals))
        }
        if rows.isEmpty {
            rows.append(Row(id: "no-goals", symbol: "target", title: "No goals yet", value: "Set goals and checks built from your Health Profile", open: .goals, filler: true))
        }
        let wentOff = rows.filter { $0.mark == .alert }.count
        return GlanceSection(id: "goals", title: "Goals and checks", symbol: "target", tint: Theme.Card.prescriptions, status: wentOff > 0 ? "\(wentOff) check\(wentOff == 1 ? "" : "s") went off" : (checkIns == 0 ? "\(goals.count) set" : "\(checkedIn) of \(checkIns) done"), rows: rows)
    }

    private func challengesSection() -> GlanceSection {
        let running = challenges.filter { $0.outcome == .active }
        var rows = running.map { challenge in
            let logged = challenge.log(on: Day.today) != nil
            return Row(id: "challenge-\(challenge.reminderID)", symbol: "flame.fill", title: challenge.title, value: "Day \(max(1, challenge.elapsedDays)) of \(challenge.goalDays) · \(challenge.streak)-day streak · \(logged ? "logged today" : "not logged yet")", mark: logged ? .done : .todo, open: .challenge(challenge))
        }
        // Ended, with a result nobody has opened yet: Personal Challenges still shows these under Active, so they're
        // named here too (never "No challenge running" beside them).
        let ended = challenges.filter { $0.outcome != .active && !$0.resultSeen }
        rows += ended.map { challenge in
            Row(id: "challenge-ended-\(challenge.reminderID)", symbol: "flag.checkered", title: challenge.title, value: "Ended · see your result", open: .challenge(challenge))
        }
        if rows.isEmpty {
            rows.append(Row(id: "no-challenge", symbol: "plus.circle", title: "No challenge running", value: "Start one and log it daily", open: .challenges, filler: true))
        }
        let logged = running.filter { $0.log(on: Day.today) != nil }.count
        let status = running.isEmpty ? (ended.isEmpty ? "None running" : "\(ended.count) ended") : "\(logged) of \(running.count) logged"
        return GlanceSection(id: "challenges", title: "Challenges", symbol: "flame.fill", tint: ChallengeStyle.accent(0), status: status, rows: rows)
    }

    private func symptoms() -> GlanceSection {
        let todays = notes.filter { calendar.isDateInToday($0.createdAt) }.sorted { $0.createdAt > $1.createdAt }
        var rows = todays.map { note in
            Row(id: "note-\(note.persistentModelID.hashValue)", symbol: note.category.symbol, title: note.category.title, value: "\(time(note.createdAt)) · \(note.text)", mark: .info, open: .note(note.persistentModelID))
        }
        if todays.isEmpty {
            let last = notes.last?.createdAt
            let free = last.map { calendar.dateComponents([.day], from: calendar.startOfDay(for: $0), to: today).day ?? 0 }
            rows.append(Row(id: "no-notes", symbol: "checkmark.seal", title: "Nothing noted today", value: free.map { "\($0) day\($0 == 1 ? "" : "s") symptom-free" } ?? "No notes yet", mark: .done, open: .symptoms, filler: true))
        }
        rows.append(Row(id: "add-note", symbol: "plus.circle", title: "Add a note", value: "How are you feeling?", open: .addSymptom, filler: true))
        return GlanceSection(id: "symptoms", title: "Symptoms", symbol: "note.text", tint: Theme.Card.symptoms, status: todays.isEmpty ? "None today" : "\(todays.count) today", rows: rows)
    }

    private func records() -> GlanceSection {
        var rows: [Row] = []
        let reportsToday = documents.filter { $0.kind == .labReport && calendar.isDateInToday($0.createdAt) }
        for report in reportsToday {
            let flagged = report.results.filter { $0.flag != .normal }.count
            rows.append(Row(id: "lab-\(report.fileID)", symbol: "testtube.2", title: report.displayTitle, value: report.isProcessing ? "Reading it…" : (flagged == 0 ? "Added today · all in range" : "Added today · \(flagged) out of range"), mark: flagged > 0 ? .alert : .done, open: .labs))
        }
        if reportsToday.isEmpty {
            let last = documents.first { $0.kind == .labReport }
            rows.append(Row(id: "no-labs", symbol: "testtube.2", title: "No new lab reports today", value: last.map { "Last: \($0.displayTitle), \(NoteDates.day($0.createdAt))" } ?? "None added yet", open: .labs, filler: true))
        }

        let summary = RecordTrends.prescriptions(in: documents)
        rows.append(Row(id: "running", symbol: "pills.fill", title: "\(summary.active.count) prescribed now", value: summary.active.isEmpty ? "None running" : summary.active.prefix(4).map(\.name).joined(separator: ", ") + (summary.active.count > 4 ? " +\(summary.active.count - 4) more" : ""), open: .prescriptions, filler: summary.active.isEmpty))
        let week = calendar.date(byAdding: .day, value: 7, to: .now) ?? .now
        for rx in documents where rx.kind == .prescription {
            guard let end = rx.endDate, end > .now, end <= week else { continue }
            rows.append(Row(id: "ending-\(rx.fileID)", symbol: "hourglass", title: "\(rx.items.first?.name ?? rx.displayTitle) ends soon", value: "Last day \(end.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))", mark: .late, open: .prescriptions))
        }
        let recent = calendar.date(byAdding: .day, value: -7, to: .now) ?? .now
        for change in summary.changes where change.date >= recent {
            rows.append(Row(id: "change-\(change.id)", symbol: change.direction == .up ? "arrow.up.circle.fill" : change.direction == .down ? "arrow.down.circle.fill" : "arrow.left.arrow.right.circle.fill", title: "\(change.medicine) dose changed", value: "\(change.from.strength) → \(change.to.strength) on \(NoteDates.day(change.date))", mark: .info, open: .prescriptions))
        }
        let flaggedToday = reportsToday.reduce(0) { $0 + $1.results.filter { $0.flag != .normal }.count }
        return GlanceSection(id: "records", title: "Records", symbol: "doc.text.fill", tint: Theme.Card.labs, status: reportsToday.isEmpty ? "\(summary.active.count) running" : (flaggedToday > 0 ? "\(flaggedToday) to look at" : "New today"), rows: rows)
    }

    private func healthProfile(_ profile: CrossProfile) -> GlanceSection {
        let watch = profile.insights.filter { $0.effect == .watch }
        let allergy = profile.insights.first { $0.id.hasPrefix("you-allergy-") }
        let todaysDocs = Set(documents.filter { calendar.isDateInToday($0.createdAt) }.map { "doc:\($0.fileID)" })
        let fresh = profile.insights.filter { !$0.entities.isDisjoint(with: todaysDocs) }
        var rows = [
            Row(id: "score", symbol: "gauge.with.dots.needle.67percent", title: "Health score \(profile.score)", value: "\(profile.band) · from \(profile.insights.count) connection\(profile.insights.count == 1 ? "" : "s")", open: .healthProfile),
        ]
        if let allergy {
            rows.append(Row(id: "allergy", symbol: "exclamationmark.triangle.fill", title: allergy.title, value: "Check before taking", mark: .alert, open: .healthProfile))
        }
        rows.append(Row(id: "watch", symbol: "eye.fill", title: "\(watch.count) to watch", value: watch.prefix(2).map(\.title).joined(separator: " · ").isEmpty ? "Nothing needs watching" : watch.prefix(2).map(\.title).joined(separator: " · "), mark: watch.isEmpty ? .done : .info, open: .healthProfile, filler: watch.isEmpty))
        if !fresh.isEmpty {
            rows.append(Row(id: "fresh", symbol: "sparkles", title: "\(fresh.count) new from today's records", value: fresh.prefix(2).map(\.title).joined(separator: " · "), open: .healthProfile))
        }
        return GlanceSection(id: "profile", title: "Health Profile", symbol: "person.text.rectangle.fill", tint: Theme.Card.myHealth, status: "\(profile.score) · \(profile.band)", rows: rows)
    }

    private func comingUp() -> GlanceSection? {
        let upcoming = reminders.filter { $0.date > .now }.sorted { $0.date < $1.date }
        let rows: [Row] = upcoming.map { reminder in
            let open: GlanceDestination
            let symbol: String
            switch reminder.kind {
            case .medicine:
                open = .medicines; symbol = "pills.fill"
            case let .challenge(id):
                symbol = "flame.fill"
                if let challenge = challenges.first(where: { $0.reminderID.uuidString == id }) { open = .challenge(challenge) } else { open = .challenges }
            case .note:
                open = .addSymptom; symbol = "note.text"
            }
            return Row(id: reminder.id, symbol: symbol, title: reminder.title, value: time(reminder.date), mark: .todo, open: open)
        }
        guard !rows.isEmpty else {
            return GlanceSection(id: "reminders", title: "Still to come", symbol: "bell.fill", tint: (photoTheme?.cream ?? Theme.ink), status: "None", rows: [
                Row(id: "no-reminders", symbol: "bell.slash", title: "No more reminders today", value: "Medicine and challenge reminders show here", open: .medicines, filler: true),
            ])
        }
        return GlanceSection(id: "reminders", title: "Still to come", symbol: "bell.fill", tint: (photoTheme?.cream ?? Theme.ink), status: "\(rows.count) today", rows: rows)
    }

    /// The reminders still to fire today, from the scheduled notifications.
    private func loadReminders() async {
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        let calendar = Day.calendar
        var found: [Reminder] = []
        for request in requests {
            guard let trigger = request.trigger as? UNCalendarNotificationTrigger, let date = trigger.nextTriggerDate(), calendar.isDateInToday(date) else { continue }
            let id = request.identifier
            let kind: Reminder.Kind
            if id.hasPrefix("med.") {
                kind = .medicine
            } else if id.hasPrefix("challenge.") {
                kind = .challenge(String(id.dropFirst("challenge.".count)))
            } else if id.hasPrefix("note.") {
                kind = .note
            } else {
                continue
            }
            found.append(Reminder(id: id, date: date, title: request.content.title, kind: kind))
        }
        reminders = found
    }
}
