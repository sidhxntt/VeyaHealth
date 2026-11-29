import SwiftUI

/// My Fitness settings: the goal, goal weight and pace, your own targets, hiding calorie numbers,
/// Apple Health, and the My Fitness switch itself. Saved in the profile (HealthDetails), so they
/// sync with the account. See DESIGN.md › My Fitness › Settings.
struct FitnessSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(HealthDetails.key) private var detailsJSON = ""
    @AppStorage(ProfileKeys.gender) private var genderRaw = Gender.male.rawValue
    @AppStorage(ProfileKeys.weightKg) private var weightKg: Double = 0
    @AppStorage(FitnessHealth.key) private var healthSync = false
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
                Eyebrow("My Fitness", color: FitnessStyle.deep)
                    .padding(.top, 28)
                Text("Goal and targets")
                    .font(Typography.cardTitle)
                    .padding(.top, 4)

                label("Your goal")
                VStack(spacing: 8) {
                    ForEach(FitnessGoal.allCases) { option in
                        FitnessGoalRow(goal: option, isOn: goal == option, ink: Theme.ink, dim: Theme.subtle, accent: FitnessStyle.accent) {
                            update {
                                $0.fitnessGoal = option
                                $0.weeklyPaceKg = nil
                            }
                        }
                    }
                }

                if goal == .loseFat || goal == .buildMuscle {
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
                        .foregroundStyle(Theme.subtle)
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
                                .foregroundStyle(Theme.subtle)
                        }
                    }
                    ValueRuler(value: d.goalWeightKg, range: 30...200, resting: weightKg > 0 ? weightKg : 70, scale: .kilos, unit: "kg", label: "Goal weight") { value in
                        update { $0.goalWeightKg = value }
                    }
                }
                .padding(14)
                .glassCard(radius: 20, shadow: false)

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
                .glassCard(radius: 20, shadow: false)
                Text("Worked out for you unless you set your own. If you have a condition such as diabetes or kidney disease, agree your targets with your doctor or dietitian.")
                    .font(Typography.caption)
                    .foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)

                label("How food shows")
                Toggle(isOn: Binding(get: { d.hideCalories ?? false }, set: { value in update { $0.hideCalories = value } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hide calorie numbers")
                            .font(Typography.subtext)
                        Text("Log what you eat and see protein, without counting calories")
                            .font(Typography.caption)
                            .foregroundStyle(Theme.subtle)
                    }
                }
                .tint(Theme.good)
                .padding(14)
                .glassCard(radius: 20, shadow: false)

                if FitnessHealth.isAvailable {
                    label("Apple Health")
                    Toggle(isOn: Binding(get: { healthSync }, set: { value in
                        if value {
                            connecting = true
                            Task { @MainActor in
                                let answered = await FitnessHealth.connect()
                                healthSync = answered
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
                                .foregroundStyle(Theme.subtle)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(Theme.good)
                    .disabled(connecting)
                    .padding(14)
                    .glassCard(radius: 20, shadow: false)
                }

                label("My Fitness")
                Toggle(isOn: Binding(get: { d.fitnessOn ?? false }, set: { value in update { $0.fitnessOn = value } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("My Fitness")
                            .font(Typography.subtext)
                        Text("Workouts, food, weight and activity, next to My Health. Off hides them; your logs are kept.")
                            .font(Typography.caption)
                            .foregroundStyle(Theme.subtle)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Theme.good)
                .padding(14)
                .glassCard(radius: 20, shadow: false)

                AsyncButton(label: "Done", tone: Theme.ink, stretches: true, instant: true, showsLine: false) {
                    dismiss()
                }
                .padding(.top, 24)
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .background(Theme.background)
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
                .fontWeight(.semibold)
                .foregroundStyle(on ? .white : Theme.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(on ? Theme.ink : Color.white.opacity(0.7), in: Capsule())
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
                        .foregroundStyle(FitnessStyle.deep)
                } else {
                    Text("Worked out for you")
                        .font(Typography.caption)
                        .foregroundStyle(Theme.subtle)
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
                        .fontWeight(.semibold)
                    Text(goal.detail)
                        .font(Typography.caption)
                        .foregroundStyle(isOn ? Color.white.opacity(0.8) : dim)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(Typography.button)
            }
            .foregroundStyle(isOn ? Color.white : ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(isOn ? accent : ground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
