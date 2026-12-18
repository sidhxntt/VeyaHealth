import Inject
import SwiftData
import SwiftUI

/// One workout as a checklist: warm-up, the main exercises and the cool-down,
/// each with this week's sets, reps or time, rest and an easier version where it
/// helps. Tap to tick off; "Workout done" logs it. See DESIGN.md › Personal Workout Plans.
struct WorkoutSessionView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let sessionID: String
    let date: Date

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkoutPlan.createdAt, order: .reverse) private var plans: [WorkoutPlan]
    /// The exercise whose drawer is open (every row has an arrow that opens it).
    @State private var demoFor: DemoPick?
    /// Finishing with only some exercises ticked asks once more first: it used to save a full workout from one tap
    /// with 2 of 7 ticked (18 Dec). Nothing ticked is left alone: that's someone who doesn't tick as they go.
    @State private var confirmingEarly = false

    private struct DemoPick: Identifiable {
        let name: String
        /// This week's sets, reps or time, as on the row.
        let detail: String
        let note: String?
        /// Its demo, if one is in the app.
        let demo: ExerciseDemos.Demo?
        var id: String { name }
    }

    var body: some View {
        Group {
            if let plan = plans.first, let session = plan.content.sessions.first(where: { $0.id == sessionID }) {
                content(plan, session)
            } else {
                VStack(spacing: 12) {
                    Text("This workout isn't in your plan any more.")
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    AsyncButton(label: "Back", leadingSymbol: "arrow.left", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false, compact: true) {
                        dismiss()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .skyBackground(.workouts)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .sheet(item: $demoFor) { pick in
            ExerciseDemoSheet(name: pick.name, detail: pick.detail, note: pick.note, demo: pick.demo)
                .environment(\.photoTheme, photoTheme)   // a sheet doesn't inherit it
        }
        .adoptsGymSet()
        .enableInjection()
    }

    /// Men-friendly: one tip for today's session from blood pressure, age and the
    /// kind of session.
    @ViewBuilder
    private func menTip(_ session: PlanSession) -> some View {
        let person = UserProfile.current
        if person.mensHealthEnabled, Day.calendar.isDateInToday(date) {
            let latest = MensCache.summary.latest
            let high = latest.map { $0.systolic >= 140 || $0.diastolic >= 90 } ?? false
            let tip: String = {
                if high, let latest {
                    return "Your last blood pressure was \(latest.systolic)/\(latest.diastolic): breathe out as you push, keep weights moderate, and stop if you feel dizzy."
                }
                switch session.kind {
                case .strength: return (person.age ?? 0) >= 40 ? "Over 40, tendons need longer to warm up: do your first set light, then build." : "Leave two reps in the tank: steady progress beats a sore week off."
                case .cardio: return "Aim for a pace where you can still talk. That's where most of the heart benefit builds."
                case .mobility: return "Hips and hamstrings tighten with desk days: hold each stretch, and breathe slowly."
                }
            }()
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: high ? "heart.text.square.fill" : "figure.stand")
                    .font(Typography.button)
                    .foregroundStyle(high ? Theme.Metric.orange : MenStyle.accent)
                    .frame(width: 36, height: 36)
                    .background((high ? Theme.Metric.orange : MenStyle.accent).opacity(0.15), in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(high ? "Blood pressure" : "Today's tip")
                        .font(Typography.caption)
                        .foregroundStyle(high ? Theme.Metric.orange : MenStyle.accent)
                    Text(tip)
                        .font(Typography.subtext)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .adaptiveGlass(radius: 22, shadow: false)
            .padding(.top, 20)
        }
    }

    /// Women-friendly: where she is in her cycle today and how to pitch the session.
    @ViewBuilder
    private func cycleTip(_ session: PlanSession) -> some View {
        let person = UserProfile.current
        let cycle = CycleCache.summary
        if person.womensHealthEnabled, person.stage?.tracksCycle ?? true, Day.calendar.isDateInToday(date),
           let phase = cycle.phase, let day = cycle.cycleDay {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "circle.dashed")
                    .font(Typography.button)
                    .foregroundStyle(phase.color)
                    .frame(width: 36, height: 36)
                    .background(phase.color.opacity(0.15), in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text("Cycle day \(day) · \(phase.title)")
                        .font(Typography.caption)
                        .foregroundStyle(phase.color)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(phase.workoutTip(for: session.kind))
                        .font(Typography.subtext)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .adaptiveGlass(radius: 22, shadow: false)
            .padding(.top, 20)
        }
    }

    private func tint(for plan: WorkoutPlan) -> DepthTint {
        let areas = GoalProgram.workout.areas
        return Theme.Depth.palette[(areas.firstIndex(of: plan.answers.goal.area) ?? 0) % Theme.Depth.palette.count]
    }

    private func content(_ plan: WorkoutPlan, _ session: PlanSession) -> some View {
        let tint = tint(for: plan)
        let log = plan.log(for: session, on: Day.key(of: date))
        let ticked = Set(log?.ticked ?? [])
        let total = session.all.count
        let done = log?.done == true

        return VStack(spacing: 0) {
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
            }
            .padding(.horizontal, ScreenLayout.margin)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow("\(Day.calendar.isDateInToday(date) ? "Today" : date.formatted(.dateTime.weekday(.wide))) · Week \(plan.week) of 4", color: (photoTheme?.tone ?? Sky.workouts.eyebrow))
                    Text(session.title)
                        .font(Typography.heading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                        .accessibilityAddTraits(.isHeader)

                    HStack(spacing: 8) {
                        chip(session.kind.title, symbol: session.kind.symbol, tint: tint.base)
                        chip("\(session.minutes) min", symbol: "clock.fill", tint: tint.base)
                        chip("\(session.main.count) exercise\(session.main.count == 1 ? "" : "s")", symbol: "list.bullet", tint: tint.base)
                    }
                    .padding(.top, 12)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(done ? "Workout done" : "\(ticked.count) of \(total) done")
                                .font(Typography.caption)
                            Spacer()
                        }
                        GeometryReader { geo in
                            Capsule().fill(tint.base.opacity(0.15))
                                .overlay(alignment: .leading) {
                                    Capsule().fill(done ? Theme.good : tint.base)
                                        .frame(width: max(8, geo.size.width * (done ? 1 : Double(ticked.count) / Double(max(total, 1)))))
                                }
                        }
                        .frame(height: 8)
                    }
                    .padding(.top, 18)
                    .animation(.snappy, value: ticked.count)

                    cycleTip(session)
                    menTip(session)

                    section("Warm-up", session.warmup, plan: plan, session: session, ticked: ticked, tint: tint)
                    section("Workout", session.main, plan: plan, session: session, ticked: ticked, tint: tint)
                    section("Cool-down", session.cooldown, plan: plan, session: session, ticked: ticked, tint: tint)

                    CareTakeView(topic: .workoutSession(session, week: plan.week))
                        .padding(.top, 20)
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .skyBackground(.workouts)
        .safeAreaInset(edge: .bottom) {
            AsyncButton(
                label: done ? "Mark as not done" : (ticked.count >= total ? "Workout done" : (confirmingEarly ? "Finish with \(ticked.count) of \(total)?" : "Finish workout")),
                symbol: done ? "arrow.uturn.backward" : "checkmark",
                // Plain white, so AsyncButton gives it the photograph's deep words (0.8 white slipped past that rule
                // and read as cream on white, 18 Dec).
                tone: done ? .white : tint.base,
                ink: done ? (photoTheme?.cream ?? Theme.ink) : .white,
                instant: true,
                showsLine: false
            ) {
                if !done, !ticked.isEmpty, ticked.count < total, !confirmingEarly {
                    withAnimation(.snappy) { confirmingEarly = true }
                } else {
                    confirmingEarly = false
                    finish(plan, session, done: !done)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.bottom, 8)
            .sensoryFeedback(.success, trigger: done)
            .onChange(of: ticked.count) { confirmingEarly = false }
        }
    }

    private func chip(_ title: String, symbol: String, tint: Color) -> some View {
        Label(title, systemImage: symbol)
            .font(Typography.caption)
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(tint.opacity(0.12), in: Capsule())
            .fixedSize()
    }

    private func section(_ title: String, _ exercises: [PlanExercise], plan: WorkoutPlan, session: PlanSession, ticked: Set<String>, tint: DepthTint) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(Typography.button)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 24)
            VStack(spacing: 0) {
                ForEach(Array(exercises.enumerated()), id: \.element.id) { index, exercise in
                    if index > 0 { Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06)).padding(.leading, 50) }
                    let isOn = ticked.contains(exercise.id)
                    HStack(alignment: .top, spacing: 0) {
                        Button { toggle(exercise, plan: plan, session: session) } label: {
                            HStack(alignment: .top, spacing: 14) {
                                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                    .font(Typography.cardTitle)
                                    .foregroundStyle(isOn ? tint.base : (photoTheme?.cream ?? Theme.ink).opacity(0.25))
                                    .contentTransition(.symbolEffect(.replace))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(exercise.name)
                                        .font(Typography.subtext)
                                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                                        .strikethrough(isOn, color: (photoTheme?.soft ?? Theme.subtle))
                                    Text(exercise.prescription(week: plan.week))
                                        .font(Typography.caption)
                                        .foregroundStyle(tint.base)
                                    if let note = exercise.note {
                                        Text(note)
                                            .font(Typography.caption)
                                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                    }
                                }
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                        .sensoryFeedback(.selection, trigger: isOn)
                        // A small arrow on every row: the exercise's drawer, up from the bottom.
                        Button {
                            demoFor = DemoPick(name: exercise.name, detail: exercise.prescription(week: plan.week),
                                               note: exercise.note, demo: ExerciseDemos.demo(for: exercise.name))
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.cream ?? Theme.ink).opacity(0.55))
                                .frame(width: 44, height: 44, alignment: .trailing)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 2)
                        .accessibilityLabel("Show \(exercise.name)")
                    }
                }
            }
            .padding(.horizontal, 16)
            .adaptiveGlass(radius: 22, shadow: false)
        }
    }

    // MARK: Logging

    private func logEntry(_ plan: WorkoutPlan, _ session: PlanSession) -> WorkoutLog {
        if let log = plan.log(for: session, on: Day.key(of: date)) { return log }
        let log = WorkoutLog(day: Day.key(of: date), sessionID: session.id)
        log.plan = plan
        context.insert(log)
        return log
    }

    private func toggle(_ exercise: PlanExercise, plan: WorkoutPlan, session: PlanSession) {
        let log = logEntry(plan, session)
        withAnimation(.snappy) {
            if let index = log.ticked.firstIndex(of: exercise.id) {
                log.ticked.remove(at: index)
            } else {
                log.ticked.append(exercise.id)
            }
        }
        try? context.save()
    }

    private func finish(_ plan: WorkoutPlan, _ session: PlanSession, done: Bool) {
        let log = logEntry(plan, session)
        withAnimation(.snappy) { log.done = done }
        try? context.save()
        if done { dismiss() }
    }
}
