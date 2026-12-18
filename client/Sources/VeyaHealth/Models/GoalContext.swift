import SwiftUI

/// A goal or check suggested from the user's own records, with the reason.
struct GoalSuggestion: Hashable, Identifiable {
    let text: String
    /// "You've averaged 6h 50m over the last 2 weeks".
    let reason: String
    let source: HealthSource
    /// Built from Edit profile rather than the records: shown with the person icon.
    var fromProfile = false
    var id: String { text }

    var symbol: String { fromProfile ? "person.crop.circle.fill" : source.symbol }
    var color: Color { fromProfile ? Theme.Card.myHealth : source.color }
}

/// Personal Goals and Checks, Care+ Setting: what the Health Profile says about
/// each area, turned into specific goals and checks with their reasons (sleep and
/// resting heart rate from Daily Metrics, symptom patterns and the links behind
/// them, medicines and dose changes, out-of-range lab results), plus the profile
/// as text for Care+ to write more. Rules first, like the workout planner, so the
/// suggestions are always grounded and safe. See DESIGN.md › Personal Goals and Checks.
@MainActor
struct GoalContext {
    let text: String
    private let sleepAverage: Double
    private let shortNights: Int
    private let heartAverage: Int
    private let stepAverage: Int
    private let notes: [SymptomNote]
    private let labs: RecordTrends.LabSummary
    private let medicines: RecordTrends.PrescriptionSummary
    private let medications: [Medication]
    private let profile: CrossProfile
    private let plan: PlanContext
    /// Edit profile: conditions, family history, lifestyle, focus.
    private let person: UserProfile

    private static var calendar: Calendar { Day.calendar }

    init(notes: [SymptomNote], documents: [MedicalDocument], medications: [Medication], now: Date = .now) {
        let calendar = Self.calendar
        let days = (1...14).compactMap { calendar.date(byAdding: .day, value: -$0, to: calendar.startOfDay(for: now)) }
        let values = days.map { SampleDaily.values(for: $0) }
        func mean(_ list: [Double]) -> Double { list.reduce(0, +) / Double(max(list.count, 1)) }
        sleepAverage = mean(values.map(\.sleep))
        shortNights = values.filter { $0.sleep < 6 }.count
        heartAverage = Int(mean(values.map(\.restingHeartRate)).rounded())
        stepAverage = Int(mean(values.map(\.steps)))
        self.notes = notes.filter { $0.createdAt >= (calendar.date(byAdding: .day, value: -30, to: now) ?? now) }
        labs = RecordTrends.labs(in: documents)
        medicines = RecordTrends.prescriptions(in: documents, now: now)
        self.medications = medications
        profile = CrossProfile.build(notes: notes, documents: documents, now: now)
        plan = PlanContext.build(notes: notes, documents: documents, now: now)
        person = UserProfile.current
        text = HealthContext.build(
            topic: CareTopic(id: "goals", source: .metrics, title: "Setting personal goals and checks", summary: "Suggest goals and checks that fit these records.", take: "", questions: []),
            notes: notes,
            documents: documents,
            medications: medications,
            now: now
        ).text
    }

    // MARK: Helpers

    /// A suggestion from Edit profile.
    private func mine(_ text: String, _ reason: String, _ source: HealthSource) -> GoalSuggestion {
        GoalSuggestion(text: text, reason: reason, source: source, fromProfile: true)
    }

    private var hasBloodPressureMedicine: Bool { medicines.active.contains { $0.category == .bloodPressure } }
    /// Folic acid or a prenatal vitamin already in their Medicines. Veya never suggests starting one (7 Dec): without
    /// it, the suggestion is to ask their doctor; with it, to keep taking what they have.
    private var takesFolicAcid: Bool {
        medications.contains { medication in
            let name = medication.name.lowercased()
            return ["folic", "folate", "prenatal"].contains { name.contains($0) }
        }
    }

    private func hours(_ value: Double) -> String { HealthProfileEngine.hours(value) }
    private func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated)) }
    private func number(_ value: Double) -> String {
        value.rounded() == value ? value.formatted(.number.precision(.fractionLength(0))) : value.formatted(.number.precision(.fractionLength(1)))
    }

    /// The most-logged kind of symptom in the last 30 days, if it came up at least twice.
    private var topSymptom: (category: SymptomCategory, count: Int)? {
        let counts = Dictionary(grouping: notes.filter { $0.category != .general }, by: \.category).mapValues(\.count)
        guard let top = counts.max(by: { $0.value < $1.value }), top.value >= 2 else { return nil }
        return (top.key, top.value)
    }

    /// Out-of-range results, newest result per test, worst first.
    private var flagged: [RecordTrends.TestTrend] {
        (labs.trends + labs.singles).filter { $0.latest.flag != .normal }
    }

    // MARK: Challenge ideas

    /// "Your Own Challenge" ideas from the records: a daily habit for each thing
    /// the profile points to, with the reason.
    func challengeIdeas() -> [GoalSuggestion] {
        var out: [GoalSuggestion] = []
        func has(_ key: String) -> RecordTrends.TestTrend? { flagged.first { $0.key == key } }

        if let link = profile.insights.first(where: { $0.id == "symptoms-sleep" && $0.effect == .watch }) {
            out.append(GoalSuggestion(text: "In Bed by 11 PM", reason: link.title, source: .symptoms))
        } else if sleepAverage < 7 {
            out.append(GoalSuggestion(text: "In Bed by 11 PM", reason: "You've averaged \(hours(sleepAverage)) a night lately", source: .metrics))
        }
        if let test = has("hba1c") ?? has("fasting glucose") {
            out.append(GoalSuggestion(text: "No Sugary Drinks", reason: "\(test.test) \(test.latest.display), above range", source: .labs))
        }
        if let test = has("ldl") ?? has("triglycerides") {
            out.append(GoalSuggestion(text: "No Fried Food", reason: "\(test.test) \(test.latest.display), above range", source: .labs))
        }
        if let bp = medicines.active.first(where: { $0.category == .bloodPressure }) {
            out.append(GoalSuggestion(text: "Cut Down on Salt", reason: "\(bp.name) for blood pressure since \(day(bp.start))", source: .prescriptions))
        }
        if plan.backCare {
            out.append(GoalSuggestion(text: "Stretch My Back Daily", reason: "Back stiffness and physiotherapy in your records", source: .symptoms))
        }
        if let note = notes.first(where: { $0.category == .stomach }) {
            out.append(GoalSuggestion(text: "No Eating After 9 PM", reason: "You noted \(note.text.lowercased().contains("late") ? "trouble after a late dinner" : "a stomach upset") on \(day(note.createdAt))", source: .symptoms))
        }
        if let note = notes.first(where: { $0.category == .eyes }) {
            out.append(GoalSuggestion(text: "20-20-20 Screen Breaks", reason: "Dry, tired eyes noted on \(day(note.createdAt))", source: .symptoms))
        }
        if notes.contains(where: { $0.category == .fatigue || $0.category == .sleep }) {
            out.append(GoalSuggestion(text: "No Caffeine After 2 PM", reason: "Tiredness and restless nights in your notes", source: .symptoms))
        }
        if stepAverage < 8000 {
            out.append(GoalSuggestion(text: "Walk After Dinner", reason: "You average \(stepAverage.formatted()) steps a day", source: .metrics))
        }
        if let top = topSymptom, top.category == .head {
            out.append(GoalSuggestion(text: "Drink 2 Litres of Water", reason: "\(top.count) headache notes in the last 30 days", source: .symptoms))
        }

        // From Edit profile.
        let d = person.details
        if person.has(.highBloodPressure), !hasBloodPressureMedicine {
            out.append(mine("Cut Down on Salt", "High blood pressure, in your profile", .prescriptions))
        }
        if person.has(.diabetes) || person.has(.prediabetes) {
            out.append(mine("No Sugary Drinks", "\(person.has(.diabetes) ? "Diabetes" : "Prediabetes"), in your profile", .labs))
        } else if person.runs(.diabetes) {
            out.append(mine("No Sugary Drinks", "Diabetes runs in your family", .labs))
        }
        if person.has(.highCholesterol) || person.runs(.heartDisease) {
            out.append(mine("No Fried Food", person.has(.highCholesterol) ? "High cholesterol, in your profile" : "Heart disease runs in your family", .labs))
        }
        if d.smoking?.smokesNow == true {
            out.append(mine("Smoke-Free Mornings", "You smoke, from your profile: start with no cigarettes before noon", .symptoms))
        }
        if d.alcohol == .often {
            out.append(mine("Alcohol-Free Weekdays", "Alcohol most weeks, from your profile", .symptoms))
        }
        if d.work == .desk {
            out.append(mine("Move Every Hour", "Desk job, from your profile", .metrics))
        }
        if person.focuses(.sleepBetter) {
            let cutoff = d.bedtime.map { UserProfile.clock(($0 - 60 + 1440) % 1440) } ?? "10 PM"
            out.append(mine("No Screens After \(cutoff)", d.bedtime == nil ? "Sleep better is one of your focuses" : "An hour before your usual bedtime", .metrics))
        }
        if person.focuses(.lessStress) || person.has(.anxiety) {
            out.append(mine("10 Minutes of Slow Breathing", person.has(.anxiety) ? "Anxiety, in your profile" : "Less stress is one of your focuses", .symptoms))
        }
        if person.focuses(.loseWeight) {
            out.append(mine("Half a Plate of Vegetables", "Lose weight is one of your focuses", .metrics))
        }
        if person.focuses(.moreEnergy) {
            out.append(mine("Drink 2 Litres of Water", "More energy is one of your focuses", .metrics))
        }
        if person.mensHealthEnabled {
            if person.details.alcohol == .often {
                out.append(mine("Alcohol-Free Weekdays", "Alcohol most weeks, from your profile", .symptoms))
            }
            if let waist = MensCache.summary.waistCm, waist >= 94 {
                out.append(mine("10,000 Steps a Day", "Your waist is \(Int(waist)) cm", .metrics))
            }
            if let mood = MensCache.summary.mood, mood.score >= 3 {
                out.append(mine("Call a Mate Every Week", "Your last mood check-in", .symptoms))
            }
        }
        if person.womensHealthEnabled {
            switch person.stage ?? .periods {
            case .pregnant:
                if takesFolicAcid {
                    out.append(mine("Prenatal Vitamin Daily", "Keeps your prenatal vitamin from Medicines on track", .prescriptions))
                }
            case .postpartum:
                out.append(mine("Pelvic Floor Daily", "A few minutes a day helps recovery after birth", .symptoms))
            case .perimenopause, .menopause:
                out.append(mine("Calcium-Rich Food Daily", "Bones need more care around menopause", .labs))
            case .periods, .trying:
                if CycleCache.summary.heavyDaysRecent >= 3 {
                    out.append(mine("Iron-Rich Food Daily", "Heavy periods in your body logs", .labs))
                }
                out.append(mine("Log My Body Daily", "Daily logs make your cycle predictions better", .symptoms))
            case .notApplicable:
                break
            }
        }
        var seen: Set<String> = []
        return out.filter { seen.insert($0.text).inserted }
    }

    // MARK: Suggestions

    /// Goals or checks for an area from the records, strongest first (may be empty).
    func suggestions(for area: TrackArea, kind: GoalKind) -> [GoalSuggestion] {
        var seen: Set<String> = []
        return rawSuggestions(for: area, kind: kind).filter { seen.insert($0.text).inserted }
    }

    private func rawSuggestions(for area: TrackArea, kind: GoalKind) -> [GoalSuggestion] {
        let goal = kind == .goal
        switch area {
        case .sleep: return goal ? sleepGoals : sleepChecks
        case .fatigue: return goal ? fatigueGoals : fatigueChecks
        case .restingHeartRate: return goal ? heartGoals : heartChecks
        case .medicationTiming: return goal ? medicineGoals : medicineChecks
        case .symptoms: return goal ? symptomGoals : symptomChecks
        case .labs: return goal ? labGoals : labChecks
        case .womensHealth: return goal ? womensGoals : womensChecks
        case .mensHealth: return goal ? mensGoals : mensChecks
        case .mind: return goal ? mindGoals : mindChecks
        case .fatLoss, .weightGain, .bodyRecomposition, .leanBulking, .endurance, .cardio:
            return goal ? workoutGoals : workoutChecks
        }
    }

    /// Every reason behind an area's suggestions, once each: what the page shows
    /// it was built from.
    func reasons(for area: TrackArea) -> [GoalSuggestion] {
        var seen: Set<String> = []
        return (suggestions(for: area, kind: .goal) + suggestions(for: area, kind: .check)).filter { seen.insert($0.reason).inserted }
    }

    private var sleepGoals: [GoalSuggestion] {
        var out: [GoalSuggestion] = []
        let usual = "You've averaged \(hours(sleepAverage)) a night over the last 2 weeks"
        if sleepAverage < 7 {
            out.append(GoalSuggestion(text: "Sleep at least 7 hours on 5 nights per week.", reason: usual, source: .metrics))
        }
        let target = min(8, ((sleepAverage + 0.5) * 4).rounded() / 4)
        if target > sleepAverage {
            out.append(GoalSuggestion(text: "Lift my average sleep from \(hours(sleepAverage)) to \(hours(target)).", reason: usual, source: .metrics))
        }
        if let link = profile.insights.first(where: { $0.id == "symptoms-sleep" && $0.effect == .watch }) {
            out.append(GoalSuggestion(text: "Be in bed by 11 PM on 5 nights per week.", reason: link.title, source: .symptoms))
        }
        if let bed = person.details.bedtime, let window = person.sleepWindow {
            if window < 7 {
                out.append(mine("Move my bedtime 30 minutes earlier, to \(UserProfile.clock((bed - 30 + 1440) % 1440)).", "Your usual times give \(hours(window)) in bed", .metrics))
            } else {
                out.append(mine("Be in bed by \(UserProfile.clock(bed)) on 5 nights per week.", "Your usual bedtime, from your profile", .metrics))
            }
        }
        if women, person.stage?.tracksCycle ?? true {
            out.append(mine("Keep a steady bedtime in the week before my period.", "Sleep is often lighter in the days before a period", .symptoms))
        }
        return out
    }

    private var sleepChecks: [GoalSuggestion] {
        var out: [GoalSuggestion] = []
        if shortNights > 0 {
            out.append(GoalSuggestion(text: "Alert me if I sleep less than 6 hours for 2 nights in a row.", reason: "\(shortNights) of the last 14 nights were under 6 hours", source: .metrics))
        }
        if let note = notes.first(where: { $0.category == .sleep }) {
            out.append(GoalSuggestion(text: "Remind me to log how rested I feel every morning.", reason: "You noted a bad night on \(day(note.createdAt))", source: .symptoms))
        }
        if women, person.stage == .perimenopause || person.stage == .menopause {
            out.append(mine("Remind me to keep my bedroom cool every night.", "Night sweats and hot flushes, around menopause", .symptoms))
        }
        return out
    }

    private var fatigueGoals: [GoalSuggestion] {
        var out: [GoalSuggestion] = []
        if let note = notes.first(where: { $0.category == .fatigue }) {
            out.append(GoalSuggestion(text: "Rate my energy 3 out of 5 or higher on 5 days per week.", reason: "You logged low energy on \(day(note.createdAt))", source: .symptoms))
        }
        for test in flagged where ["vitamin d", "vitamin b12", "haemoglobin", "hemoglobin", "tsh", "hba1c"].contains(test.key) {
            out.append(GoalSuggestion(text: "Retest \(test.test) as agreed with my doctor, to see if it's behind low energy.", reason: "\(test.test) \(test.latest.display) (\(test.latest.flag == .low ? "low" : "high")) on \(day(test.last.date))", source: .labs))
            if out.count >= 3 { break }
        }
        if sleepAverage < 7 {
            out.append(GoalSuggestion(text: "Sleep at least 7 hours on 5 nights per week to help energy.", reason: "You've averaged \(hours(sleepAverage)) a night", source: .metrics))
        }
        if person.focuses(.moreEnergy) {
            out.append(mine("Rate my energy 3 out of 5 or higher on 5 days per week.", "More energy is one of your focuses", .symptoms))
        }
        if person.has(.thyroid) {
            out.append(mine("Take my thyroid tablet on an empty stomach every morning.", "Thyroid, in your profile", .prescriptions))
        }
        if men, (person.age ?? 0) >= 40, notes.contains(where: { $0.category == .fatigue }) {
            out.append(mine("Ask my doctor whether a morning testosterone test makes sense.", "Ongoing tiredness after 40 can have many causes, low testosterone is one", .labs))
        }
        if women, cycle.heavyDaysRecent >= 3 || person.isPregnant {
            out.append(mine("Eat an iron-rich food with vitamin C every day.", person.isPregnant ? "Iron needs rise in pregnancy" : "Heavy periods in your body logs can lower iron", .labs))
        }
        return out
    }

    private var fatigueChecks: [GoalSuggestion] {
        guard let note = notes.first(where: { $0.category == .fatigue }) else { return [] }
        return [GoalSuggestion(text: "Alert me if my energy rating drops below 2 for 3 days in a row.", reason: "You logged low energy on \(day(note.createdAt))", source: .symptoms)]
    }

    private var heartGoals: [GoalSuggestion] {
        [GoalSuggestion(text: "Keep resting heart rate between \(heartAverage - 5) and \(heartAverage + 5) bpm.", reason: "Your usual resting heart rate is \(heartAverage) bpm", source: .metrics)]
    }

    private var heartChecks: [GoalSuggestion] {
        var out: [GoalSuggestion] = []
        let bp = medicines.active.first { $0.category == .bloodPressure }
        out.append(GoalSuggestion(
            text: "Alert me if resting heart rate stays above \(heartAverage + 10) bpm for 3 days in a row.",
            reason: bp.map { "\($0.name) for blood pressure since \(day($0.start)); your usual is \(heartAverage) bpm" } ?? "Your usual resting heart rate is \(heartAverage) bpm",
            source: bp == nil ? .metrics : .prescriptions
        ))
        if let link = profile.insights.first(where: { $0.id == "symptoms-heart" }) {
            out.append(GoalSuggestion(text: "Remind me to note how I feel when my resting heart rate is high.", reason: link.title, source: .symptoms))
        }
        if men, !person.has(.highBloodPressure), !person.runs(.highBloodPressure) {
            out.append(mine("Alert me if my blood pressure is 140/90 or higher.", "Men's blood pressure tends to rise earlier: log readings in Men's Health", .metrics))
        }
        if person.has(.highBloodPressure) || person.runs(.highBloodPressure) {
            out.append(mine("Remind me to check my blood pressure every Sunday.", person.has(.highBloodPressure) ? "High blood pressure, in your profile" : "High blood pressure runs in your family", .prescriptions))
        }
        return out
    }

    private var medicineGoals: [GoalSuggestion] {
        var out: [GoalSuggestion] = []
        let scheduled = medications.filter { $0.schedule != .asNeeded && !$0.times.isEmpty }
        for medication in scheduled.prefix(2) {
            let time = MedicationText.time(medication.times[0])
            out.append(GoalSuggestion(text: "Take \(medication.name) at \(time) on 7 days per week.", reason: "\(medication.doseText), \(medication.scheduleText.lowercased())", source: .prescriptions))
        }
        // Doses taken against due over the last 7 days.
        let days = (0..<7).compactMap { Self.calendar.date(byAdding: .day, value: -$0, to: Self.calendar.startOfDay(for: .now)) }
        var due = 0, taken = 0
        for medication in scheduled {
            for date in days {
                let key = Day.key(of: date, calendar: Self.calendar)
                let times = medication.dueTimes(on: key)
                due += times.count
                taken += times.filter { medication.log(at: $0, on: key)?.takenAt != nil }.count
            }
        }
        if due > 0 {
            let share = Int((Double(taken) / Double(due) * 100).rounded())
            out.append(GoalSuggestion(text: "Take 95% or more of my doses on time this month.", reason: "You took \(share)% of doses in the last 7 days", source: .prescriptions))
        }
        return out
    }

    private var medicineChecks: [GoalSuggestion] {
        var out: [GoalSuggestion] = []
        for change in medicines.changes where (Self.calendar.dateComponents([.day], from: change.date, to: .now).day ?? 99) <= 30 {
            out.append(GoalSuggestion(text: "Remind me about my new \(change.medicine) \(change.to.strength) dose every day for 2 weeks.", reason: "Changed from \(change.from.strength) on \(day(change.date))", source: .prescriptions))
        }
        if !medications.isEmpty {
            out.append(GoalSuggestion(text: "Alert me if a dose is more than an hour late.", reason: "\(medications.count) medicine\(medications.count == 1 ? "" : "s") on your list", source: .prescriptions))
        }
        return out
    }

    private var symptomGoals: [GoalSuggestion] {
        var out: [GoalSuggestion] = []
        if let top = topSymptom {
            let name = top.category.title.lowercased()
            out.append(GoalSuggestion(text: "Have 5 or more \(name)-free days per week.", reason: "\(top.count) \(name) notes in the last 30 days", source: .symptoms))
            out.append(GoalSuggestion(text: "Log every \(name) within an hour, with what I was doing.", reason: "To see what sets off your \(name)", source: .symptoms))
        }
        if person.has(.migraine) {
            out.append(mine("Log every migraine within an hour, with my sleep and meals that day.", "Migraine, in your profile", .symptoms))
        }
        if person.has(.asthma) {
            out.append(mine("Note any day I need my reliever inhaler.", "Asthma, in your profile", .symptoms))
        }
        if person.has(.anxiety) || person.has(.depression) {
            out.append(mine("Note how my mood was every evening for 2 weeks.", "\(person.has(.anxiety) ? "Anxiety" : "Depression"), in your profile", .symptoms))
        }
        if person.stage == .postpartum {
            out.append(mine("Rate my mood every evening for the next 4 weeks.", "The weeks after birth, from your profile", .symptoms))
        }
        return out
    }

    private var symptomChecks: [GoalSuggestion] {
        var out: [GoalSuggestion] = []
        if let top = topSymptom {
            let name = top.category.title.lowercased()
            out.append(GoalSuggestion(text: "Alert me if \(name) is logged 3 days in a row.", reason: "\(top.count) \(name) notes in the last 30 days", source: .symptoms))
        }
        // A possible side effect the profile found.
        if let link = profile.insights.first(where: { $0.id.hasPrefix("rx-side-") }) {
            out.append(GoalSuggestion(text: "Remind me to tell my doctor if this keeps happening on my new medicine.", reason: link.title, source: .prescriptions))
        }
        if men, let note = notes.first(where: { $0.category == .urinary }) {
            out.append(mine("Alert me if urinary & prostate is logged 3 days in a row.", "You noted a urinary symptom on \(day(note.createdAt))", .symptoms))
        }
        if women, let note = notes.first(where: { $0.category == .period }) {
            out.append(mine("Alert me if period & pelvic is logged 3 days in a row.", "You noted period pain on \(day(note.createdAt))", .symptoms))
        }
        return out
    }

    private var labGoals: [GoalSuggestion] {
        flagged.prefix(3).map { test in
            let side = test.latest.flag == .high ? "above" : "below"
            if let previous = test.previous {
                return GoalSuggestion(
                    text: "Bring \(test.test) into range (\(test.latest.range) \(test.unit)) by my next test, as agreed with my doctor.",
                    reason: "\(number(previous.value)) → \(number(test.last.value)) \(test.unit), still \(side) range",
                    source: .labs
                )
            }
            return GoalSuggestion(
                text: "Retest \(test.test) within 3 months, as agreed with my doctor.",
                reason: "\(test.latest.display) on \(day(test.last.date)), \(side) range",
                source: .labs
            )
        }
    }

    private var labChecks: [GoalSuggestion] {
        var out: [GoalSuggestion] = []
        if let test = flagged.first, let due = Self.calendar.date(byAdding: .month, value: 3, to: test.last.date) {
            out.append(GoalSuggestion(text: "Remind me to retest \(test.test) around \(due.formatted(.dateTime.day().month(.abbreviated))).", reason: "Last \(test.latest.display) on \(day(test.last.date))", source: .labs))
        }
        if !flagged.isEmpty {
            out.append(GoalSuggestion(text: "Alert me when a new report has results marked high or low.", reason: "\(flagged.count) result\(flagged.count == 1 ? "" : "s") out of range now", source: .labs))
        }
        if person.has(.diabetes) {
            out.append(mine("Remind me to test HbA1c every 3 months.", "Diabetes, in your profile", .labs))
        } else if person.has(.prediabetes) {
            out.append(mine("Remind me to test HbA1c every 6 months.", "Prediabetes, in your profile", .labs))
        } else if person.runs(.diabetes) {
            out.append(mine("Remind me to test fasting blood sugar once a year.", "Diabetes runs in your family", .labs))
        }
        if person.has(.highCholesterol) || person.runs(.heartDisease) {
            out.append(mine("Remind me to check my cholesterol once a year.", person.has(.highCholesterol) ? "High cholesterol, in your profile" : "Heart disease runs in your family", .labs))
        }
        if person.has(.thyroid) {
            out.append(mine("Remind me to test TSH every 6 months.", "Thyroid, in your profile", .labs))
        }
        if men, let age = person.age, age >= (person.details.prostateFamily == true ? 45 : 50), age <= 70 {
            out.append(mine("Remind me to talk to my doctor about a PSA test once a year.", person.details.prostateFamily == true ? "Prostate cancer in your family: the talk starts at 45" : "The PSA talk is recommended from 50", .labs))
        }
        if women {
            if cycle.heavyDaysRecent >= 3 {
                out.append(mine("Remind me to test haemoglobin and ferritin once a year.", "Heavy periods in your body logs", .labs))
            } else if person.isPregnant {
                out.append(mine("Remind me to check haemoglobin at each trimester.", "Low iron is common in pregnancy", .labs))
            }
            if !person.has(.thyroid), cycle.irregular != nil {
                out.append(mine("Remind me to ask about a TSH test.", "Irregular cycles can come from the thyroid", .labs))
            }
        }
        return out
    }

    // MARK: Mind

    private var mind: MindSummary { MindCache.summary }

    private var mindGoals: [GoalSuggestion] {
        var out: [GoalSuggestion] = []
        if mind.streak < 3 {
            out.append(mine("Log my mood every day.", mind.moods.isEmpty ? "Start your mood record in Mind" : "A few days logged so far: a daily log shows what lifts it", .symptoms))
        }
        let tags = mind.topTags.map { $0.0 }
        if tags.contains("Anxious") || tags.contains("Stressed") || tags.contains("Overwhelmed") || person.has(.anxiety) || person.focuses(.lessStress) {
            out.append(mine("Do 5 minutes of slow breathing every day.", tags.contains("Anxious") || tags.contains("Stressed") ? "Stressed or anxious often in your mood logs" : person.has(.anxiety) ? "Anxiety, in your profile" : "Less stress is one of your focuses", .symptoms))
        }
        if tags.contains("Lonely") || (person.mensHealthEnabled && (mind.average ?? 5) < 3) {
            out.append(mine("Talk to a friend or family member twice a week.", tags.contains("Lonely") ? "Lonely often in your mood logs" : "Time with people is one of the best things for mood", .symptoms))
        }
        if stepAverage < 6000 || (mind.average ?? 5) < 3 {
            out.append(mine("Get outside for 20 minutes every day.", "Daylight and a walk lift mood: you average \(stepAverage.formatted()) steps", .metrics))
        }
        if sleepAverage < 7 {
            out.append(mine("Keep screens out of bed every night.", "You've averaged \(hours(sleepAverage)) of sleep, and sleep and mood move together", .metrics))
        }
        if person.has(.depression) || person.has(.anxiety) || mind.latest(.phq9) != nil {
            out.append(mine("Do a mood check every 2 weeks.", person.has(.depression) ? "Depression, in your profile" : person.has(.anxiety) ? "Anxiety, in your profile" : "To see the trend in your scores", .symptoms))
        }
        return out
    }

    private var mindChecks: [GoalSuggestion] {
        var out: [GoalSuggestion] = []
        out.append(mine("Alert me if my mood is low 3 days in a row.", mind.lowRun > 0 ? "\(mind.lowRun) low day\(mind.lowRun == 1 ? "" : "s") in a row now" : "Catches a slide early", .symptoms))
        if let phq = mind.latest(.phq9) {
            out.append(mine("Alert me if my PHQ-9 score is 10 or more.", "Your last mood check was \(phq.score) on \(day(phq.day))", .symptoms))
        } else if person.has(.depression) {
            out.append(mine("Alert me if my PHQ-9 score is 10 or more.", "Depression, in your profile", .symptoms))
        }
        if let gad = mind.latest(.gad7) {
            out.append(mine("Alert me if my GAD-7 score is 10 or more.", "Your last anxiety check was \(gad.score) on \(day(gad.day))", .symptoms))
        } else if person.has(.anxiety) {
            out.append(mine("Alert me if my GAD-7 score is 10 or more.", "Anxiety, in your profile", .symptoms))
        }
        out.append(mine("Remind me to log my mood every evening.", "A daily moment to check in with yourself", .symptoms))
        return out
    }

    // MARK: Men's Health

    private var men: Bool { person.mensHealthEnabled }
    private var mens: MensSummary { MensCache.summary }

    private var mensGoals: [GoalSuggestion] {
        var out: [GoalSuggestion] = []
        if let waist = mens.waistCm, waist >= 94 {
            out.append(mine("Bring my waist from \(Int(waist)) cm to under 94 cm.", "Your waist is \(Int(waist)) cm: over 94 cm raises heart and diabetes risk", .metrics))
        }
        if person.has(.highBloodPressure) || (mens.average.map { $0.systolic >= 130 } ?? false) {
            out.append(mine("Measure my blood pressure 3 mornings a week.", mens.average.map { "Your 14-day average is \($0.systolic)/\($0.diastolic)" } ?? "High blood pressure, in your profile", .prescriptions))
        } else {
            out.append(mine("Measure my blood pressure once a week.", mens.latest == nil ? "No reading logged yet" : "Men's blood pressure tends to rise earlier", .metrics))
        }
        if person.details.alcohol == .often {
            out.append(mine("Have at least 3 alcohol-free days every week.", "Alcohol most weeks, from your profile", .symptoms))
        }
        if (person.age ?? 0) >= 40 || person.focuses(.getStronger) {
            out.append(mine("Do 2 strength workouts every week.", (person.age ?? 0) >= 40 ? "Muscle starts to drop from your 40s" : "Get stronger is one of your focuses", .metrics))
        }
        if let age = person.age, (15...60).contains(age) {
            out.append(mine("Do my testicular self-check every month.", "Testicular cancer is most common from 15 to 49, and very treatable when found early", .symptoms))
        }
        if let mood = mens.mood, mood.score >= 3 {
            out.append(mine("Talk to someone I trust about how I've been feeling.", "Your last mood check-in on \(day(mood.day))", .symptoms))
        }
        return out
    }

    private var mensChecks: [GoalSuggestion] {
        var out: [GoalSuggestion] = []
        let bpReason = mens.latest.map { "Last reading \($0.systolic)/\($0.diastolic) on \(day($0.day))" } ?? (person.has(.highBloodPressure) ? "High blood pressure, in your profile" : "Catch a rise early")
        out.append(mine("Alert me if my blood pressure is 140/90 or higher.", bpReason, .metrics))
        if let prostate = mens.prostate, prostate.night >= 1 {
            out.append(mine("Alert me if I get up to pee 2 or more times a night.", "Up \(prostate.night) time\(prostate.night == 1 ? "" : "s") a night in your last prostate check", .symptoms))
        } else if (person.age ?? 0) >= 50 {
            out.append(mine("Alert me if I get up to pee 2 or more times a night.", "A common early prostate sign from 50", .symptoms))
        }
        out.append(mine("Alert me if my mood check-in is 3 or more.", mens.mood.map { "Last check-in on \(day($0.day))" } ?? "Men are less likely to say when they're struggling", .symptoms))
        if let age = person.age, (15...60).contains(age) {
            out.append(mine("Remind me to do a testicular self-check every month.", "Two minutes, once a month", .symptoms))
        }
        if person.has(.highBloodPressure) || mens.highReadings > 0 {
            out.append(mine("Remind me to check my blood pressure every Sunday.", mens.highReadings > 0 ? "\(mens.highReadings) high reading\(mens.highReadings == 1 ? "" : "s") this month" : "High blood pressure, in your profile", .prescriptions))
        }
        return out
    }

    // MARK: Women's Health

    private var women: Bool { person.womensHealthEnabled }
    private var cycle: CycleSummary { CycleCache.summary }

    private var womensGoals: [GoalSuggestion] {
        var out: [GoalSuggestion] = []
        switch person.stage ?? .periods {
        case .pregnant:
            out.append(takesFolicAcid
                ? mine("Take my prenatal vitamin every day.", "It's in your medicines", .prescriptions)
                : mine("Ask my doctor about folic acid and iron in pregnancy.", "You're pregnant, from your profile", .prescriptions))
            out.append(mine("Do 3 sets of pelvic floor exercises every day.", "Pregnancy, from your profile", .symptoms))
            out.append(mine("Walk 20 to 30 minutes on 5 days per week.", "Gentle activity helps in pregnancy, as agreed with your midwife", .metrics))
        case .postpartum:
            out.append(mine("Do 3 sets of pelvic floor exercises every day.", "Recovery after birth, from your profile", .symptoms))
            out.append(mine("Rate my mood every evening for the next 4 weeks.", "The weeks after birth, from your profile", .symptoms))
        case .perimenopause, .menopause:
            out.append(mine("Eat a calcium-rich food every day.", "Bones need more care around menopause", .labs))
            out.append(mine("Do 2 strength or weight-bearing workouts every week.", "Keeps bones strong around menopause", .metrics))
        case .trying:
            out.append(takesFolicAcid
                ? mine("Take my folic acid every day.", "It's in your medicines", .prescriptions)
                : mine("Ask my doctor about folic acid before pregnancy.", "Trying to conceive, from your profile", .prescriptions))
            out.append(mine("Log my period and body every day this month.", "Better logs, better fertile-window predictions", .symptoms))
        case .periods:
            out.append(mine("Log my period and body every day this month.", cycle.hasData ? "Daily logs make your predictions better" : "Start your cycle history", .symptoms))
            if cycle.heavyDaysRecent >= 3 {
                out.append(mine("Eat an iron-rich food every day during my period.", "\(cycle.heavyDaysRecent) heavy days in your recent logs", .labs))
            }
        case .notApplicable:
            break
        }
        if let note = notes.first(where: { $0.category == .period }) {
            out.append(mine("Use a heat pad, a walk or stretching for period pain first.", "You noted period pain on \(day(note.createdAt))", .symptoms))
        }
        return out
    }

    private var womensChecks: [GoalSuggestion] {
        var out: [GoalSuggestion] = []
        if person.stage?.tracksCycle ?? true {
            out.append(mine("Alert me if my period is more than 7 days late.", cycle.hasData ? "Your cycles average \(cycle.averageCycle) days" : "You track your cycle in Women's Health", .symptoms))
            out.append(mine("Alert me if my cycle is longer than 35 days.", "Long cycles are worth mentioning to your doctor", .symptoms))
            out.append(mine("Alert me if I have more than 3 heavy days in a period.", cycle.heavyDaysRecent > 0 ? "\(cycle.heavyDaysRecent) heavy days in your recent logs" : "Heavy bleeding can lower iron", .labs))
        }
        out.append(mine("Remind me to check my breasts every month.", "A monthly self-check helps you notice changes early", .symptoms))
        return out
    }

    private var workoutGoals: [GoalSuggestion] {
        var out: [GoalSuggestion] = []
        let target = max(6000, min(10000, ((stepAverage + 1500) / 500) * 500))
        out.append(GoalSuggestion(text: "Walk \(target.formatted()) steps a day on 5 days per week.", reason: "You average \(stepAverage.formatted()) steps a day", source: .metrics))
        if plan.backCare {
            out.append(GoalSuggestion(text: "Do 10 minutes of gentle back mobility on 3 days per week.", reason: "Back stiffness and physiotherapy in your records", source: .symptoms))
        }
        if plan.bloodSugar {
            let fromLabs = flagged.contains { $0.key == "hba1c" }
            out.append(GoalSuggestion(text: "Take a 10-minute walk after dinner on 5 days per week.", reason: fromLabs ? "HbA1c above range in your lab reports" : "\(person.has(.diabetes) ? "Diabetes" : "Prediabetes"), in your profile", source: .labs, fromProfile: !fromLabs))
        }
        if person.focuses(.loseWeight), let bmi = person.bmi, bmi >= 23 {
            out.append(mine("Lose 2 kg over the next 8 weeks.", "BMI \(number(bmi)), from your height and weight", .metrics))
        }
        if person.focuses(.getStronger) {
            out.append(mine("Do 2 strength workouts every week.", "Get stronger is one of your focuses", .metrics))
        }
        if person.details.work == .desk {
            out.append(mine("Get up and walk for 5 minutes every hour on workdays.", "Desk job, in your profile", .metrics))
        }
        return out
    }

    private var workoutChecks: [GoalSuggestion] {
        var out: [GoalSuggestion] = []
        if let bp = medicines.active.first(where: { $0.category == .bloodPressure }) {
            out.append(GoalSuggestion(text: "Alert me if resting heart rate stays above \(heartAverage + 10) bpm for 3 days in a row.", reason: "\(bp.name) for blood pressure since \(day(bp.start))", source: .prescriptions))
        }
        if plan.dizziness {
            out.append(GoalSuggestion(text: "Remind me to stop and sit if I feel dizzy during exercise.", reason: "A recent note mentions dizziness", source: .symptoms))
        }
        return out
    }
}
