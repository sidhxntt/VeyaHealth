import SwiftUI

/// My Fitness settings: the goal, goal weight and pace, your own targets, hiding calorie numbers,
/// Apple Health, and the My Fitness switch itself. Saved in the profile (HealthDetails), so they
/// sync with the account. See DESIGN.md › My Fitness › Settings.
struct FitnessSettingsSheet: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    @Environment(\.dismiss) private var dismiss
    @AppStorage(HealthDetails.key) private var detailsJSON = ""
    @AppStorage(ProfileKeys.gender) private var genderRaw = Gender.male.rawValue
    @AppStorage(ProfileKeys.weightKg) private var weightKg: Double = 0
    @AppStorage(FitnessHealth.key) private var healthSync = false
    /// This iPhone only: what last went wrong with Apple Health.
    @AppStorage(FitnessHealth.problemKey) private var healthProblem = ""
    @State private var connecting = false

    private var details: HealthDetails { UserProfile.resolvedDetails(detailsJSON, gender: genderRaw) }

    private func update(_ change: (inout HealthDetails) -> Void) {
        var copy = details
        change(&copy)
        withAnimation(.snappy) { detailsJSON = copy.json }
    }

    var body: some View {
        let d = details
        let goal = d.fitnessGoal ?? .keepFit
        let targets = FitnessTargets.today
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Eyebrow("My Fitness", color: photoTheme?.tone ?? FitnessStyle.deep)
                    .padding(.top, 28)
                Text("Goal and targets")
                    .font(Typography.cardTitle)
                    .padding(.top, 4)

                label("Your goal")
                VStack(spacing: 8) {
                    ForEach(FitnessGoal.allCases) { option in
                        FitnessGoalRow(goal: option, isOn: goal == option, ink: (photoTheme?.cream ?? Theme.ink), dim: (photoTheme?.soft ?? Theme.subtle), accent: FitnessStyle.accent) {
                            update {
                                $0.fitnessGoal = option
                                $0.weeklyPaceKg = nil
                            }
                        }
                    }
                }

                // No pace to pick when no calorie gap is set for this person: say why instead, kindly.
                if goal == .loseFat, let reason = targets.noDeficit {
                    label("How fast to lose")
                    Text(reason)
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .adaptiveGlass(radius: 20, shadow: false)
                } else if goal == .loseFat || goal == .buildMuscle {
                    label(goal == .loseFat ? "How fast to lose" : "How fast to gain")
                    let paces: [Double] = goal == .loseFat ? [-0.25, -0.5, -0.75] : [0.25, 0.5]
                    let current = d.weeklyPaceKg ?? goal.defaultPace
                    HStack(spacing: 8) {
                        ForEach(paces, id: \.self) { pace in
                            pill("\(FoodText.kg(abs(pace))) kg a week", on: abs(current - pace) < 0.01) { update { $0.weeklyPaceKg = pace } }
                        }
                    }
                    Text(goal == .loseFat ? "0.5 kg a week is a steady pace most people can keep. Faster can cost muscle and energy." : "A slow gain keeps it mostly muscle.")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                }

                label("Goal weight")
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(d.goalWeightKg.map { "\(FoodText.kg($0)) kg" } ?? "Not set")
                            .font(Typography.subtext)
                        Spacer()
                        if d.goalWeightKg != nil {
                            Button("Clear") { update { $0.goalWeightKg = nil } }
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        }
                    }
                    ValueRuler(value: d.goalWeightKg, range: 30...200, resting: weightKg > 0 ? weightKg : 70, scale: .kilos, unit: "kg", label: "Goal weight") { value in
                        update { $0.goalWeightKg = value }
                    }
                    if let range = UserProfile.current.healthyWeightRange {
                        Text("A healthy weight for your height is \(FoodText.kg(range.lowerBound)) to \(FoodText.kg(range.upperBound)) kg (BMI 18.5 to 22.9).")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let warning = FitnessTargets.goalWeightWarning(UserProfile.current) {
                        Text(warning)
                            .font(Typography.caption)
                            .foregroundStyle(Theme.Metric.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(14)
                .adaptiveGlass(radius: 20, shadow: false)

                label("About you and food")
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Has eating or your weight ever been hard for you?")
                            .font(Typography.subtext)
                        Text("Such as an eating disorder, or dieting that took over. If so, My Fitness won't set a calorie gap, and you can hide calorie numbers. You don't have to answer.")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 8) {
                        pill("Yes", on: d.eatingDisorderHistory == true) { update { $0.eatingDisorderHistory = true; $0.hideCalories = true } }
                        pill("No", on: d.eatingDisorderHistory == false) { update { $0.eatingDisorderHistory = false } }
                        pill("Rather not say", on: d.eatingDisorderHistory == nil) { update { $0.eatingDisorderHistory = nil } }
                    }
                    if UserProfile.current.isPostpartum {
                        Toggle(isOn: Binding(get: { d.breastfeeding ?? false }, set: { value in update { $0.breastfeeding = value } })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Breastfeeding")
                                    .font(Typography.subtext)
                                Text("Adds the energy it takes to your targets")
                                    .font(Typography.caption)
                                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            }
                        }
                        .tint(Theme.good)
                    }
                    if UserProfile.current.has(.diabetes) {
                        Toggle(isOn: Binding(get: { d.insulin ?? false }, set: { value in update { $0.insulin = value } })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("I take insulin")
                                    .font(Typography.subtext)
                                Text("Eating less can bring low sugars: we'll remind you to check doses with your doctor")
                                    .font(Typography.caption)
                                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .tint(Theme.good)
                    }
                }
                .padding(14)
                .adaptiveGlass(radius: 20, shadow: false)

                label("Daily targets")
                VStack(spacing: 0) {
                    targetRow("Calories", value: d.calorieTarget ?? targets.calories, unit: "kcal", custom: d.calorieTarget != nil, range: 1000...5000, step: 50) { value in
                        update { $0.calorieTarget = value }
                    } reset: {
                        update { $0.calorieTarget = nil }
                    }
                    Divider().opacity(0.5)
                    targetRow("Protein", value: d.proteinTarget ?? targets.protein, unit: "g", custom: d.proteinTarget != nil, range: 30...300, step: 5) { value in
                        update { $0.proteinTarget = value }
                    } reset: {
                        update { $0.proteinTarget = nil }
                    }
                }
                .padding(.horizontal, 14)
                .adaptiveGlass(radius: 20, shadow: false)
                Text("Worked out for you unless you set your own. If you have a condition such as diabetes or kidney disease, agree your targets with your doctor or dietitian.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                ForEach(targets.notes.filter { $0 != FitnessTargets.goalWeightWarning(UserProfile.current) && $0 != targets.noDeficit }, id: \.self) { note in
                    Label(note, systemImage: "exclamationmark.circle.fill")
                        .font(Typography.caption)
                        .foregroundStyle(targets.belowSafeFloor && note.hasPrefix("Your own target") ? Theme.Metric.orange : (photoTheme?.cream ?? Theme.ink))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                }

                label("How food shows")
                Toggle(isOn: Binding(get: { d.hideCalories ?? false }, set: { value in update { $0.hideCalories = value } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hide calorie numbers")
                            .font(Typography.subtext)
                        Text("Log what you eat and see protein, without counting calories")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                }
                .tint(Theme.good)
                .padding(14)
                .adaptiveGlass(radius: 20, shadow: false)

                if FitnessHealth.isAvailable {
                    label("Apple Health")
                    Toggle(isOn: Binding(get: { healthSync }, set: { value in
                        if value {
                            connecting = true
                            Task { @MainActor in
                                let status = await FitnessHealth.connect()
                                // On when anything may be saved; refused stays off and says how to turn it on.
                                healthSync = status == .allowed || status == .partly
                                connecting = false
                            }
                        } else {
                            healthSync = false
                        }
                    })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Food and weight with Apple Health")
                                .font(Typography.subtext)
                            Text("Saves what you log here to Apple Health, and brings in food from other apps and weigh-ins from a smart scale")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(Theme.good)
                    .disabled(connecting)
                    .padding(14)
                    .adaptiveGlass(radius: 20, shadow: false)
                    if !healthProblem.isEmpty {
                        Label(healthProblem, systemImage: "exclamationmark.triangle.fill")
                            .font(Typography.caption)
                            .foregroundStyle(Theme.Metric.orange)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 8)
                    }
                }

                label("My Fitness")
                Toggle(isOn: Binding(get: { d.fitnessOn ?? false }, set: { value in update { $0.fitnessOn = value } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("My Fitness")
                            .font(Typography.subtext)
                        Text("Workouts, food, weight and activity, next to My Health. Off hides them; your logs are kept.")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Theme.good)
                .padding(14)
                .adaptiveGlass(radius: 20, shadow: false)

                AsyncButton(label: "Done", tone: (photoTheme?.cream ?? Theme.ink), stretches: true, instant: true, showsLine: false) {
                    dismiss()
                }
                .padding(.top, 24)
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .adaptiveGround()
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(Typography.subtext)
            .padding(.top, 22)
            .padding(.bottom, 8)
    }

    private func pill(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Typography.caption)
                .foregroundStyle(on ? (photoTheme?.deep ?? .white) : (photoTheme?.cream ?? Theme.ink))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(on ? (photoTheme?.cream ?? Theme.ink) : (photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.7)), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func targetRow(_ title: String, value: Int, unit: String, custom: Bool, range: ClosedRange<Int>, step: Int,
                           onSet: @escaping (Int) -> Void, reset: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typography.subtext)
                if custom {
                    Button("Use the worked-out target", action: reset)
                        .font(Typography.caption)
                        .foregroundStyle(photoTheme == nil ? FitnessStyle.deep : FitnessStyle.light)
                } else {
                    Text("Worked out for you")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
            }
            Spacer()
            Stepper(value: Binding(get: { value }, set: { onSet($0) }), in: range, step: step) {
                Text("\(value.formatted()) \(unit)")
                    .font(Typography.subtext)
                    .monospacedDigit()
            }
            .fixedSize()
        }
        .padding(.vertical, 12)
    }
}

/// One goal to pick, as a row (onboarding and settings).
struct FitnessGoalRow: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let goal: FitnessGoal
    let isOn: Bool
    var ink: Color = Theme.ink
    var dim: Color = Theme.subtle
    var accent: Color = FitnessStyle.accent
    /// The row's ground when not picked.
    var ground: Color = .white.opacity(0.7)
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: goal.symbol)
                    .font(Typography.subtext)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(goal.title)
                        .font(Typography.subtext)
                    Text(goal.detail)
                        .font(Typography.caption)
                        .foregroundStyle(isOn ? (photoTheme?.deep ?? Color.white).opacity(0.8) : (photoTheme?.soft ?? dim))
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(Typography.button)
            }
            .foregroundStyle(isOn ? (photoTheme?.deep ?? Color.white) : (photoTheme?.cream ?? ink))
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(isOn ? (photoTheme?.cream ?? accent) : (photoTheme.map { $0.cream.opacity(0.1) } ?? ground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
