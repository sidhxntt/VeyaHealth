import SwiftUI

/// Anything Care+ can explain besides a symptom note: a lab trend, a dose change,
/// a Health Profile connection, a Daily Metrics insight. Each shows a short Care+
/// take (written on the device the first time and saved, with `take` shown until
/// then or when Apple Intelligence isn't available) and opens a Care+ chat with
/// the topic pinned, like a note. See DESIGN.md › Care+ everywhere.
struct CareTopic: Hashable, Identifiable {
    let id: String
    let source: HealthSource
    /// "LDL 134 → 118 mg/dL".
    let title: String
    /// The facts behind it, for the model and the pinned card.
    let summary: String
    /// Written in advance: shown until the on-device take is ready.
    let take: String
    /// Suggested questions in the chat.
    let questions: [String]

    init(id: String, source: HealthSource, title: String, summary: String, take: String, questions: [String]) {
        self.id = id
        self.source = source
        self.title = title
        self.summary = summary
        self.take = take
        self.questions = Self.womenAware(questions, id: id, source: source)
    }

    /// Women-friendly and Men-friendly: one question each, right after the first,
    /// so they show without scrolling (the list keeps its length unless both are
    /// on). See DESIGN.md › Women-friendly and › Men-friendly.
    private static func womenAware(_ questions: [String], id: String, source: HealthSource) -> [String] {
        let person = UserProfile.current
        // A magazine story keeps its own four questions.
        guard !questions.isEmpty, !id.hasPrefix("magazine:") else { return questions }
        var extra: [String] = []
        if person.womensHealthEnabled, !id.hasPrefix("womens:") {
            let stage = person.stage ?? .periods
            let menopause = stage == .perimenopause || stage == .menopause
            if id.hasPrefix("lab:") {
                extra.append("Is the normal range different for women?")
            } else if id.hasPrefix("workout") {
                extra.append(stage == .pregnant ? "Is this safe in pregnancy?" : menopause ? "How does this help around menopause?" : "How should I train around my period?")
            } else if source == .prescriptions || id.hasPrefix("medicine") || id.hasPrefix("dose") {
                extra.append(stage == .pregnant ? "Is it safe in pregnancy?" : stage == .postpartum ? "Is it safe while breastfeeding?" : stage == .trying ? "Is it safe while trying to conceive?" : "Can it affect my period or the pill?")
            } else if source == .metrics {
                extra.append(stage == .pregnant ? "How does pregnancy change this?" : menopause ? "Could menopause affect this?" : "Could my cycle affect this?")
            } else {
                extra.append(stage == .pregnant ? "Is this normal in pregnancy?" : menopause ? "Could this be menopause?" : "Could this be linked to my cycle?")
            }
        }
        if person.mensHealthEnabled, !id.hasPrefix("mens:"), !id.hasPrefix("mind:") {
            if id.hasPrefix("lab:") {
                extra.append("Is the normal range different for men?")
            } else if id.hasPrefix("workout") {
                extra.append("Is this safe for my heart and blood pressure?")
            } else if source == .prescriptions || id.hasPrefix("medicine") || id.hasPrefix("dose") {
                extra.append("Can it affect my prostate, sex life or blood pressure?")
            } else if source == .metrics {
                extra.append("Is this normal for a man my age?")
            } else {
                extra.append("Could this be linked to my heart or prostate?")
            }
        }
        var out = questions
        for (offset, question) in extra.enumerated() where !out.contains(question) {
            out.insert(question, at: min(1 + offset, out.count))
        }
        return Array(out.prefix(max(questions.count, 1 + extra.count)))
    }
}

// MARK: - Opening Care+

/// Opens Care+ about a topic, from anywhere. Set in `ContentView`.
struct OpenCare {
    let perform: @MainActor (CareTopic) -> Void

    @MainActor func callAsFunction(_ topic: CareTopic) { perform(topic) }
}

private struct OpenCareKey: EnvironmentKey {
    static var defaultValue: OpenCare { OpenCare { _ in } }
}

extension EnvironmentValues {
    var openCare: OpenCare {
        get { self[OpenCareKey.self] }
        set { self[OpenCareKey.self] = newValue }
    }
}

// MARK: - Topics

@MainActor
extension CareTopic {
    private static func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated)) }

    private static func number(_ value: Double) -> String {
        value.rounded() == value ? value.formatted(.number.precision(.fractionLength(0))) : value.formatted(.number.precision(.fractionLength(1)))
    }

    /// What a kind of prescription is for, in plain words.
    static func condition(of category: DocumentCategory) -> String {
        switch category {
        case .heart: "cholesterol"
        case .diabetes: "blood sugar"
        case .bloodPressure: "blood pressure"
        case .thyroid: "thyroid"
        case .mind: "mood or sleep"
        case .infection: "infection"
        case .allergy: "allergy"
        case .bones: "joints and muscles"
        default: category.title.lowercased()
        }
    }

    /// One test across reports.
    static func labTrend(_ trend: RecordTrends.TestTrend) -> CareTopic {
        let latest = trend.latest
        let side = latest.flag == .high ? "above" : "below"
        let out = latest.flag != .normal
        let title: String
        let summary: String
        let take: String
        if let previous = trend.previous {
            let change = trend.change
            let percent = Int((abs(trend.percent) * 100).rounded())
            title = "\(trend.test) \(number(previous.value)) → \(number(trend.last.value)) \(trend.unit)"
            summary = "\(trend.test) was \(number(previous.value)) \(trend.unit) on \(day(previous.date)) and \(number(trend.last.value)) on \(day(trend.last.date)) (\(change >= 0 ? "+" : "−")\(number(abs(change))), \(percent)%). Normal range \(latest.range). "
                + (out ? "Still \(side) range." : "In range.")
            switch (trend.direction, out) {
            case (.improved, false):
                take = "\(trend.test) is back in range. Whatever changed since \(day(previous.date)) seems to be working; keep it up and retest when your doctor suggests."
            case (.improved, true):
                take = "\(trend.test) is moving the right way but is still \(side) range. It may need more time on the current plan; ask your doctor whether the plan is enough."
            case (.worse, _):
                take = "\(trend.test) has moved further \(side) range since \(day(previous.date)). That's worth raising with your doctor, especially if you've noticed related symptoms."
            case (.steady, true):
                take = "\(trend.test) hasn't really changed and is still \(side) range. Ask your doctor whether the plan needs adjusting."
            case (.steady, false):
                take = "\(trend.test) is steady and in range. Nothing to act on."
            }
        } else {
            title = "\(trend.test) \(latest.display)"
            summary = "Only one result so far: \(latest.display) on \(day(trend.last.date)). Normal range \(latest.range)."
            take = out
                ? "\(trend.test) is \(side) range on its only test so far. A repeat test would show whether it's a one-off."
                : "\(trend.test) is in range on its first test. A repeat later will show the trend."
        }
        return CareTopic(
            id: "lab:\(trend.key)",
            source: .labs,
            title: title,
            summary: summary,
            take: take,
            questions: [
                "What does this mean for me?",
                out ? "Why is my \(trend.test) still \(latest.flag == .high ? "high" : "low")?" : "Is this a good result?",
                "What can I do to improve it?",
                "When should I retest?",
            ]
        )
    }

    /// The same medicine at a new strength.
    static func doseChange(_ change: RecordTrends.DoseChange) -> CareTopic {
        let condition = condition(of: change.category)
        let take: String
        let first: String
        switch change.direction {
        case .up:
            take = "A higher dose can mean your \(condition) needed more control, or it can be a planned step-up after starting low. Your next tests and your doctor can tell which."
            first = "Does a higher dose mean it's getting worse?"
        case .down:
            take = "A lower dose often means your \(condition) is better controlled, or that side effects were a concern. Ask your doctor what to watch for on the new dose."
            first = "Does a lower dose mean it's getting better?"
        case .switched:
            take = "The prescription for \(change.medicine) changed. Ask your doctor what the change is for and what to watch for."
            first = "Why might it have changed?"
        }
        return CareTopic(
            id: "dose:\(change.id)",
            source: .prescriptions,
            title: "\(change.medicine) \(change.from.strength) → \(change.to.strength)",
            summary: "\(change.medicine) went from \(change.from.strength) (since \(day(change.from.start))) to \(change.to.strength) on \(day(change.date)), for \(condition). Now: \(change.to.instructions).",
            take: take,
            questions: [first, "What side effects should I watch for?", "Why might my doctor have changed it?", "What should I ask at my next visit?"]
        )
    }

    /// The medicines over the last months.
    static func medicines(_ summary: RecordTrends.PrescriptionSummary) -> CareTopic {
        let active = summary.active.map(\.name)
        let finished = summary.finished.map(\.name)
        let changes = summary.changes.map { "\($0.medicine) \($0.from.strength) → \($0.to.strength) on \(day($0.date))" }
        let text = "Taking now: \(active.isEmpty ? "nothing" : active.joined(separator: ", ")). "
            + (finished.isEmpty ? "" : "Finished: \(finished.joined(separator: ", ")). ")
            + (changes.isEmpty ? "No dose changes." : "Dose changes: \(changes.joined(separator: "; ")).")
        return CareTopic(
            id: "medicines",
            source: .prescriptions,
            title: "\(active.count) medicine\(active.count == 1 ? "" : "s") now, \(changes.count) dose change\(changes.count == 1 ? "" : "s")",
            summary: text,
            take: changes.isEmpty
                ? "Your prescriptions have stayed steady. Keep a list of what you take for each appointment."
                : "Your doctor has adjusted \(changes.count == 1 ? "a dose" : "some doses") recently. Bring this list to your next visit and ask what each change is for.",
            questions: ["What do my medicines tell you about my health?", "Can any of these interact?", "What side effects should I watch for?", "What should I ask my doctor?"]
        )
    }

    /// A Health Profile connection.
    static func connection(_ insight: CrossInsight) -> CareTopic {
        let take: String
        switch insight.effect {
        case .watch: take = "This is a pattern in your records worth raising with your doctor, not a diagnosis. Keep logging so the picture gets clearer."
        case .helping: take = "This looks like it's working in your favour. Keep going and keep logging, so the profile can tell if it changes."
        case .neutral: take = "This helps rule a cause in or out. It doesn't move your score."
        }
        return CareTopic(
            id: "link:\(insight.id)",
            source: insight.sources.first ?? .metrics,
            title: insight.title,
            summary: insight.detail,
            take: take,
            questions: ["What does this mean for me?", "What should I ask my doctor?", "What can I do about it?", "How sure is this link?"]
        )
    }

    /// The Health Profile as a whole.
    static func profile(_ profile: CrossProfile) -> CareTopic {
        let helping = profile.insights.filter { $0.effect == .helping }.count
        let watch = profile.insights.filter { $0.effect == .watch }
        let top = watch.prefix(3).map(\.title)
        return CareTopic(
            id: "profile",
            source: .metrics,
            title: "Health score \(profile.score), \(profile.band)",
            summary: "\(profile.insights.count) connections across Daily Metrics, Lab Reports, Prescriptions and Symptoms: \(helping) helping, \(watch.count) to watch."
                + (top.isEmpty ? "" : " To watch: \(top.joined(separator: "; "))."),
            take: watch.isEmpty
                ? "Your records point the right way. Keep logging so the profile keeps up."
                : "A few things are worth a closer look, starting with \(watch[0].title.lowercased()). Bring them to your next appointment.",
            questions: ["Why is my score \(profile.score)?", "What should I focus on first?", "Why do I keep getting headaches?", "What should I ask my doctor?"]
        )
    }

    /// Mindfulness: mood, check-ins and what's been weighing on you. Care+ stays
    /// calm, never diagnoses, and points to help when it matters.
    static func mind(summary: String) -> CareTopic {
        let person = UserProfile.current
        var questions = ["Why might I be feeling like this?", "What helps on a low day?", "How do I sleep better when my mind won't switch off?", "When should I talk to a doctor?"]
        if person.womensHealthEnabled {
            switch person.stage ?? .periods {
            case .pregnant: questions[1] = "Is it normal to feel anxious in pregnancy?"
            case .postpartum: questions[1] = "Is this the baby blues or something more?"
            case .perimenopause, .menopause: questions[1] = "Can menopause affect my mood?"
            default: questions[1] = "Why do I feel low before my period?"
            }
        } else if person.mensHealthEnabled {
            questions[1] = "Why do I feel angry or on edge so much?"
        }
        return CareTopic(
            id: "mind:general",
            source: .symptoms,
            title: "How you're feeling",
            summary: summary.isEmpty ? "No mood logs yet." : summary,
            take: "Whatever's on your mind, you can say it here. It stays private to your account. Care+ listens, gives ideas that help, and tells you when it's worth getting support.",
            questions: questions
        )
    }

    /// Men's health: heart, prostate, mood and what the logs say.
    static func mensHealth(summary: String) -> CareTopic {
        CareTopic(
            id: "mens:general",
            source: .metrics,
            title: "Men's health",
            summary: summary.isEmpty ? "No men's logs yet." : summary,
            take: "Your blood pressure, waist, check-ins and lab results are read together here. Ask about anything, however awkward; it stays private to your account.",
            questions: ["Is my blood pressure OK for my age?", "Should I have a PSA test?", "Why do I get up at night to pee?", "How do I lower my heart risk?"]
        )
    }

    /// Women's health: the life stage and what the logs say.
    static func womensHealth(stage: LifeStage?, summary: String) -> CareTopic {
        let questions: [String] = switch stage ?? .periods {
        case .pregnant: ["Is this symptom normal in pregnancy?", "What should I eat this trimester?", "Which medicines are safe now?", "When should I call my doctor?"]
        case .postpartum: ["Is it normal to feel low after birth?", "When can I exercise again?", "How do I get my iron back up?", "What should I ask at my 6-week check?"]
        case .perimenopause, .menopause: ["What helps hot flushes?", "Why is my sleep worse?", "How do I protect my bones?", "What should I ask my doctor?"]
        case .trying: ["When am I most likely to conceive?", "What should I take before pregnancy?", "Can my cycle tell me anything?", "When should we see a doctor?"]
        default: ["Is my cycle normal?", "Why am I tired before my period?", "What helps period cramps?", "Should I worry about heavy periods?"]
        }
        return CareTopic(
            id: "womens:\(stage?.rawValue ?? "general")",
            source: .symptoms,
            title: stage.map { "Women's health · \($0.title)" } ?? "Women's health",
            summary: summary.isEmpty ? "No body logs yet." : summary,
            take: "Your body logs, symptoms and lab results are read together here. Ask about anything that feels off; you know your body best.",
            questions: questions
        )
    }

    /// A medicine from Medicines Reminder Logging.
    static func medicine(_ medication: Medication) -> CareTopic {
        CareTopic(
            id: "medicine:\(medication.name)",
            source: .prescriptions,
            title: "\(medication.name), \(medication.doseText)",
            summary: "\(medication.scheduleText)\(medication.food == .any ? "" : ", \(medication.food.title.lowercased())"). Taken since \(day(Day.local(medication.startDate))); today: \(medication.todayStatus.lowercased()).",
            take: "Take it as your doctor or pharmacist told you. If you miss a dose, check the leaflet or ask your pharmacist rather than doubling up.",
            questions: ["What is this medicine for?", "What side effects should I watch for?", "What if I miss a dose?", "Can I take it with my other medicines?"]
        )
    }

    /// The personal workout plan as a whole.
    static func workoutPlan(_ plan: WorkoutPlan) -> CareTopic {
        let content = plan.content
        let answers = plan.answers
        let sessions = content.sessions.map { "\(Calendar.current.shortWeekdaySymbols[$0.weekday - 1]) \($0.title)" }.joined(separator: ", ")
        let limits = answers.limits.isEmpty ? "none" : answers.limits.map(\.title).sorted().joined(separator: ", ")
        return CareTopic(
            id: "workout:plan",
            source: .metrics,
            title: content.title,
            summary: "\(content.summary) Week \(plan.week) of 4. Sessions: \(sessions). Working around: \(limits). Built around: \(content.notes.map(\.text).joined(separator: " "))",
            // By the week it's in: "start a little easier" isn't advice for week 4 (18 Dec).
            take: plan.week <= 1
                ? "Start a little easier than you think you need to; consistency over the four weeks matters more than any single session."
                : (plan.week >= 4
                    ? "Last week of this plan: finish it steadily, then build the next one from how these four weeks went."
                    : "Keep the sessions steady. Add a little only where last week felt comfortable; consistency matters more than any single session."),
            questions: ["Why is my plan built this way?", "Is this safe with my medicines?", "What if I miss a session?", "How should I feel after a workout?"]
        )
    }

    /// One workout from the plan.
    static func workoutSession(_ session: PlanSession, week: Int) -> CareTopic {
        let moves = session.main.map { "\($0.name) (\($0.prescription(week: week)))" }.joined(separator: "; ")
        return CareTopic(
            id: "workout:\(session.id)",
            source: .metrics,
            title: session.title,
            summary: "\(session.kind.title) session, \(session.minutes) minutes, week \(week) of 4: \(moves).",
            take: session.kind == .strength
                ? "Pick a weight that leaves two or three reps in the tank, and keep the form clean over the numbers."
                : (session.kind == .cardio ? "Aim to finish feeling you could have done a bit more. Breathing hard is fine; gasping isn't." : "Move slowly and stay within what's comfortable; mobility shouldn't hurt."),
            questions: ["How do I do these exercises safely?", "What if something hurts?", "Can I swap an exercise?", "What should I eat around this workout?"]
        )
    }

    /// A personal goal or check.
    static func goal(_ goal: PersonalGoal) -> CareTopic {
        let isCheck = goal.kind == .check
        return CareTopic(
            id: "goal:\(goal.areaID):\(goal.text)",
            source: .metrics,
            title: goal.text,
            summary: "A \(goal.kind.singular.lowercased()) for \(goal.area.title.lowercased()), set on \(day(goal.createdAt))\(goal.isFromCare ? " from Care+'s suggestions" : "").",
            take: isCheck
                ? "Checks catch drift early. If this one fires more than once, it's worth a word with your doctor or coach."
                : "A clear, steady target. Hitting it most weeks matters more than a perfect week now and then.",
            questions: isCheck
                ? ["What should I do if this check fires?", "Is this limit right for me?", "How does it fit with my health records?"]
                : ["How do I reach this goal?", "Is this target right for me?", "What if I miss it some weeks?", "How does it fit with my health records?"]
        )
    }

    /// A Daily Metrics insight card.
    static func metrics(_ insight: HealthInsight) -> CareTopic {
        CareTopic(
            id: "metrics:\(insight.id)",
            source: .metrics,
            title: insight.text,
            summary: insight.detail,
            take: "On its own this is one pattern; Care+ can read it alongside your labs, prescriptions and notes.",
            questions: ["What does this mean for me?", "How can I improve it?", "Is it linked to my other records?"]
        )
    }

    /// A Daily Metrics tab (Sleep, Activity, Vitals) as a whole.
    static func metricsTab(id: String, title: String, summary: String, take: String, questions: [String]) -> CareTopic {
        CareTopic(id: "metrics:\(id)", source: .metrics, title: title, summary: summary, take: take, questions: questions)
    }
}
