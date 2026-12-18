import Inject
import SwiftData
import SwiftUI

/// Personal Workout Plans: an intro until there's a plan, then the plan. This
/// week as a day strip, the chosen day's session (or rest), then subtabs: Plan
/// (every session this week), Targets (weekly targets, workouts done, the user's
/// own workout goals) and Why (what it works around from the Health Profile, and
/// Care+). See DESIGN.md › Personal Workout Plans.
struct WorkoutPlanView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    var onSetup: () -> Void = {}
    var onOpenSession: (String, Date) -> Void = { _, _ in }
    var onAddTarget: () -> Void = {}

    private enum Tab: Hashable { case plan, targets, why }

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.openCare) private var openCare
    @Query(sort: \WorkoutPlan.createdAt, order: .reverse) private var plans: [WorkoutPlan]
    @Query(sort: \PersonalGoal.createdAt) private var allGoals: [PersonalGoal]
    @State private var selected = Day.calendar.startOfDay(for: Day.now)
    @State private var tab: Tab = .plan

    private var workoutGoals: [PersonalGoal] { allGoals.filter { $0.area.program == .workout } }

    var body: some View {
        Group {
            if let plan = plans.first {
                planView(plan)
            } else {
                intro
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .adoptsGymSet()
        .enableInjection()
    }

    private func tint(for plan: WorkoutPlan) -> DepthTint {
        let areas = GoalProgram.workout.areas
        return Theme.Depth.palette[(areas.firstIndex(of: plan.answers.goal.area) ?? 0) % Theme.Depth.palette.count]
    }

    /// Monday to Sunday of this week.
    private var week: [Date] {
        let calendar = Day.calendar
        let today = calendar.startOfDay(for: Day.now)
        let mondayOffset = (calendar.component(.weekday, from: today) + 5) % 7
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0 - mondayOffset, to: today) }
    }

    // MARK: Intro

    private var intro: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { dismiss() } label: {
                Image(systemName: "arrow.left")
                    .font(Typography.button)
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            EmptyStateView(
                heading: "Personal Workout Plans",
                art: "Cycling",
                artHeight: 170,
                tint: (photoTheme?.tone ?? Sky.workouts.eyebrow),
                eyebrow: "Tailored to you",
                title: "A plan built from your goals and your health records",
                message: "Answer a few questions. Veya Health builds four weeks of sessions around your time, equipment and body, and Care+ explains it.",
                benefits: [
                    EmptyStateBenefit(symbol: "calendar", title: "A real weekly plan", detail: "Sessions on your days, with sets, reps and time"),
                    EmptyStateBenefit(symbol: "heart.text.square.fill", title: "Shaped by your records", detail: "Works around a bad back, blood pressure and more"),
                    EmptyStateBenefit(symbol: "checkmark.circle.fill", title: "Tick it off", detail: "Check off each exercise and log the workout"),
                ],
                actionTitle: "Build my plan",
                actionSymbol: "sparkles",
                action: onSetup,
                margin: 0
            )
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .padding(.horizontal, ScreenLayout.margin)
        .skyBackground(.workouts)
    }

    // MARK: Plan

    private func planView(_ plan: WorkoutPlan) -> some View {
        let content = plan.content
        let tint = tint(for: plan)
        return VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "arrow.left")
                        .frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Back")
                Spacer()
                Button(action: onSetup) {
                    Label("Adjust", systemImage: "slider.horizontal.3")
                        .font(Typography.caption)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.7)), in: Capsule())
                }
                .accessibilityLabel("Adjust plan")
            }
            .font(Typography.button)
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .buttonStyle(.plain)
            .padding(.horizontal, ScreenLayout.margin)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // The cyclist sits on the title's line, clear of Adjust above it (it used to crowd the button).
                    HStack(alignment: .bottom, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Eyebrow("Week \(plan.week) of 4 · \(plan.answers.goal.title)", color: (photoTheme?.tone ?? Sky.workouts.eyebrow))
                            Text("Your Workout Plan")
                                .font(Typography.heading)
                                .lineLimit(1)
                                .minimumScaleFactor(0.4)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityAddTraits(.isHeader)
                        }
                        Spacer(minLength: 0)
                        LottieArt("Cycling")
                            .frame(width: 92, height: 92)
                            .accessibilityHidden(true)
                    }
                    .padding(.top, 20)

                    weekStrip(plan, tint: tint)
                        .padding(.top, 18)

                    dayCard(plan, tint: tint)
                        .padding(.top, 12)

                    SubTabs(selection: $tab, tabs: [
                        SubTab(value: .plan, title: "Plan", count: content.sessions.count),
                        SubTab(value: .targets, title: "Targets"),
                        SubTab(value: .why, title: "Why"),
                    ])
                    .padding(.top, 22)

                    Group {
                        switch tab {
                        case .plan: planList(plan, tint: tint)
                        case .targets: targets(plan, tint: tint)
                        case .why: why(plan, tint: tint)
                        }
                    }
                    .id(tab)
                    .transition(.opacity)
                    .padding(.top, 14)

                    Text("Not medical advice. Check with your doctor before starting a new exercise plan, and stop if anything hurts or you feel unwell.")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 20)
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 32)
                .animation(.snappy, value: tab)
                .animation(.snappy, value: selected)
            }
            .scrollIndicators(.hidden)
        }
        .skyBackground(.workouts)
    }

    /// Monday to Sunday: the session's icon on training days (a green check once
    /// done), a faint dot on rest days; today ringed, the chosen day filled.
    private func weekStrip(_ plan: WorkoutPlan, tint: DepthTint) -> some View {
        let calendar = Day.calendar
        return HStack(spacing: 0) {
            ForEach(week, id: \.self) { day in
                let key = Day.key(of: day, calendar: calendar)
                let session = plan.session(on: key)
                let done = session.flatMap { plan.log(for: $0, on: key) }?.done == true
                let isSelected = calendar.isDate(day, inSameDayAs: selected)
                let isToday = calendar.isDateInToday(day)
                Button {
                    selected = day
                } label: {
                    VStack(spacing: 6) {
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(Typography.caption)
                            .foregroundStyle(isSelected ? (photoTheme?.cream ?? Theme.ink) : (photoTheme?.soft ?? Theme.subtle))
                        ZStack {
                            if done {
                                Circle().fill(Theme.good)
                                Image(systemName: "checkmark")
                                    .font(Typography.caption)
                                    .fontWeight(.bold)
                                    .foregroundStyle(.white)
                            } else if let session {
                                Circle().fill(isSelected ? tint.base : tint.base.opacity(0.15))
                                Image(systemName: session.kind.symbol)
                                    .font(Typography.caption)
                                    .foregroundStyle(isSelected ? .white : tint.base)
                            } else {
                                Circle().fill(isSelected ? (photoTheme?.cream ?? Theme.ink).opacity(0.12) : (photoTheme?.cream ?? Theme.ink).opacity(0.04))
                                Circle().fill((photoTheme?.soft ?? Theme.subtle).opacity(0.5)).frame(width: 5, height: 5)
                            }
                        }
                        .frame(width: 36, height: 36)
                        .overlay {
                            if isToday { Circle().stroke((photoTheme?.cream ?? Theme.ink), lineWidth: 1.5).padding(-4) }
                        }
                        Text(day.formatted(.dateTime.day()))
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(day.formatted(.dateTime.weekday(.wide))): \(session?.title ?? "rest day")\(done ? ", done" : "")")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 6)
        .adaptiveGlass(radius: 24)
        .sensoryFeedback(.selection, trigger: selected)
    }

    /// The chosen day: its session on the goal's colour with a button to start (or
    /// continue, or look back), or a rest day.
    @ViewBuilder
    private func dayCard(_ plan: WorkoutPlan, tint: DepthTint) -> some View {
        let calendar = Day.calendar
        let dayName = calendar.isDateInToday(selected) ? "Today" : selected.formatted(.dateTime.weekday(.wide))
        if let session = plan.session(on: Day.key(of: selected, calendar: calendar)) {
            let log = plan.log(for: session, on: Day.key(of: selected, calendar: calendar))
            let ticked = log?.ticked.count ?? 0
            let total = session.all.count
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: session.kind.symbol)
                        .font(Typography.subtext)
                        .frame(width: 38, height: 38)
                        .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.55)), in: Circle())
                    Text("\(dayName) · \(session.kind.title)")
                        .font(Typography.subtext)
                    Spacer(minLength: 8)
                    if log?.done == true {
                        Label("Done", systemImage: "checkmark.circle.fill")
                            .font(Typography.caption)
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.5)), in: Capsule())
                            .fixedSize()
                    }
                }
                Text(session.title)
                    .font(Typography.cardTitle)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 14)
                Text("\(session.minutes) min · \(session.main.count) exercise\(session.main.count == 1 ? "" : "s") · \(session.focus)")
                    .font(Typography.caption)
                    .opacity(0.85)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                if ticked > 0, log?.done != true {
                    GeometryReader { geo in
                        Capsule().fill(.white.opacity(0.3))
                            .overlay(alignment: .leading) {
                                Capsule().fill(.white).frame(width: max(8, geo.size.width * Double(ticked) / Double(max(total, 1))))
                            }
                    }
                    .frame(height: 6)
                    .padding(.top, 14)
                }
                AsyncButton(
                    label: log?.done == true ? "See workout" : (ticked > 0 ? "Continue · \(ticked) of \(total)" : "Start workout"),
                    symbol: "arrow.right",
                    tone: .white,
                    ink: (photoTheme?.cream ?? Theme.ink),
                    stretches: true,
                    instant: true,
                    showsLine: false
                ) {
                    onOpenSession(session.id, selected)
                }
                .padding(.top, 18)
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .adaptiveDepthCard(tint, radius: 28)
        } else {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "moon.zzz.fill")
                    .font(Typography.subtext)
                    .foregroundStyle(Theme.Metric.purple)
                    .frame(width: 40, height: 40)
                    .background(Theme.Metric.purple.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(dayName) · Rest day")
                        .font(Typography.button)
                    Text("Muscles grow back stronger on rest days. An easy walk and a few stretches help you recover.")
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .adaptiveGlass(radius: 24, shadow: false)
        }
    }

    // MARK: Subtabs

    private func date(for weekday: Int) -> Date {
        week.first { Day.calendar.component(.weekday, from: $0) == weekday } ?? .now
    }

    private func planList(_ plan: WorkoutPlan, tint: DepthTint) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(plan.content.sessions.enumerated()), id: \.element.id) { index, session in
                if index > 0 { Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06)) }
                let day = date(for: session.weekday)
                let done = plan.log(for: session, on: Day.key(of: day))?.done == true
                Button { onOpenSession(session.id, day) } label: {
                    HStack(spacing: 12) {
                        Text(Calendar.current.shortWeekdaySymbols[session.weekday - 1])
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .frame(width: 34, alignment: .leading)
                        Image(systemName: done ? "checkmark" : session.kind.symbol)
                            .font(Typography.caption)
                            .fontWeight(done ? .bold : .regular)
                            .foregroundStyle(done ? .white : tint.base)
                            .frame(width: 34, height: 34)
                            .background(done ? Theme.good : tint.base.opacity(0.14), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.title)
                                .font(Typography.subtext)
                                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                            Text("\(session.minutes) min · \(session.main.count) exercise\(session.main.count == 1 ? "" : "s")")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .adaptiveGlass(radius: 24, shadow: false)
    }

    private func targets(_ plan: WorkoutPlan, tint: DepthTint) -> some View {
        let due = plan.content.sessions.count
        let done = plan.doneThisWeek
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                ZStack {
                    ProgressRing(progress: due == 0 ? 0 : Double(done) / Double(due), lineWidth: 9, color: tint.base, track: tint.base.opacity(0.15))
                    Text("\(done)/\(due)")
                        .font(Typography.numeral(22))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 8)
                }
                .frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Workouts this week")
                        .font(Typography.button)
                    Text(done >= due ? "Week done. Nice work." : "\(due - done) to go this week")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .adaptiveGlass(radius: 24, shadow: false)

            VStack(alignment: .leading, spacing: 0) {
                Text("This plan's targets")
                    .font(Typography.button)
                    .padding(.vertical, 12)
                ForEach(plan.content.targets, id: \.self) { target in
                    Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
                    Label {
                        Text(target)
                            .font(Typography.subtext)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "target")
                            .foregroundStyle(tint.base)
                    }
                    .padding(.vertical, 12)
                }
            }
            .padding(.horizontal, 16)
            .adaptiveGlass(radius: 24, shadow: false)

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Your workout goals")
                        .font(Typography.button)
                    Spacer()
                    Button(action: onAddTarget) {
                        Label("Add", systemImage: "plus")
                            .font(Typography.caption)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 12)
                if workoutGoals.isEmpty {
                    Text("Add your own targets alongside the plan, like 150 cardio minutes a week.")
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 14)
                }
                ForEach(workoutGoals, id: \.persistentModelID) { goal in
                    Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: goal.area.symbol)
                            .font(Typography.caption)
                            .frame(width: 30, height: 30)
                            .background((photoTheme?.cream ?? Theme.ink).opacity(0.06), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(goal.text)
                                .font(Typography.subtext)
                                .fixedSize(horizontal: false, vertical: true)
                            Text("\(goal.area.title) · \(goal.kind.singular)")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 12)
                    .contextMenu {
                        Button(role: .destructive) {
                            withAnimation { context.delete(goal) }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .adaptiveGlass(radius: 24, shadow: false)
        }
    }

    private func why(_ plan: WorkoutPlan, tint: DepthTint) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Built around you")
                    .font(Typography.button)
                Text(plan.content.summary)
                    .font(Typography.subtext)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(plan.content.notes) { note in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: note.symbol)
                            .font(Typography.caption)
                            .foregroundStyle(tint.base)
                            .frame(width: 30, height: 30)
                            .background(tint.base.opacity(0.12), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(note.source)
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            Text(note.text)
                                .font(Typography.subtext)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .adaptiveGlass(radius: 24, shadow: false)

            CareTakeView(topic: .workoutPlan(plan))

            AsyncButton(label: "Ask Care+", leadingSymbol: "sparkles", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false) {
                openCare(.workoutPlan(plan))
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
        }
    }
}

// MARK: - The gym set

/// A plan made before the gym set is moved onto it when a workout screen opens
/// (`WorkoutPlan.adoptGymSet`): its strength sessions' Workout lists are made again
/// from the 23 exercises that have a demo. It runs again if an older copy of the
/// plan arrives by sync, and does nothing once the plan is on the gym set.
private struct GymSetAdoption: ViewModifier {
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkoutPlan.createdAt, order: .reverse) private var plans: [WorkoutPlan]
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query private var documents: [MedicalDocument]

    func body(content: Content) -> some View {
        content.task(id: plans.first?.contentJSON) {
            guard let plan = plans.first, plan.needsGymSet else { return }
            plan.adoptGymSet(context: PlanContext.build(notes: notes, documents: documents))
            try? context.save()
        }
    }
}

extension View {
    /// On the workout screens: see `GymSetAdoption`.
    func adoptsGymSet() -> some View { modifier(GymSetAdoption()) }
}
