import Charts
import Inject
import SwiftData
import SwiftUI

/// Food and Calories (My Fitness): a day's food against its targets, meal by meal, with what
/// other apps logged, the week, and Care+. Add opens the food sheet (search, barcode, photo,
/// quick add). See DESIGN.md › My Fitness › Food and Calories.
struct FoodView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    /// Diet plans (DESIGN.md › My Fitness › Diet plans): today's plan when one is running, else the chooser.
    var onOpenDietPlans: () -> Void = {}
    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.openCare) private var openCare
    @Query(sort: \FoodEntry.day) private var foods: [FoodEntry]
    @Query(sort: \WeightEntry.day) private var weights: [WeightEntry]
    @AppStorage(HealthDetails.key) private var detailsJSON = ""
    @AppStorage(FitnessHealth.key) private var healthSync = false
    private let profileWatch = ProfileWatch()

    @State private var day = Day.calendar.startOfDay(for: .now)
    @State private var adding: MealSlot?
    @State private var editing: FoodEntry?
    @State private var settings = false
    @State private var otherApps: Nutrients?
    @State private var appeared = false
    /// The calendar for picking any day of the past year.
    @State private var picking = false

    var body: some View {
        let _ = profileWatch.stamp
        let summary = FitnessSummary(foods: foods.map(\.snapshot), weights: weights.map(\.snapshot))
        let targets = Day.calendar.isDateInToday(day) ? FitnessTargets.today : FitnessTargets.build(person: .current)
        let hide = UserProfile.current.details.hideCalories ?? false
        let total = summary.total(on: day) + (otherApps ?? .zero)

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
                Button(action: onOpenDietPlans) {
                    Image(systemName: "menucard")
                        .font(Typography.button)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Diet plans")
                .accessibilityHint("Plans made for your goal, calories and diet")
                Button { settings = true } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(Typography.button)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .frame(width: 44, height: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Targets and settings")
            }
            .padding(.horizontal, ScreenLayout.margin)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow("Food and calories", color: photoTheme?.tone ?? FitnessStyle.deep)
                    SplitHeading(heading(total: total, targets: targets, hide: hide))
                        .padding(.top, 6)

                    dayStrip
                        .padding(.top, 16)

                    FitnessTodayCard(today: total, targets: targets, hide: hide)
                        .allowsHitTesting(false)
                        .padding(.top, 14)
                        .opacity(appeared ? 1 : 0)
                        .scaleEffect(appeared ? 1 : 0.96)

                    extras(total: total, targets: targets, hide: hide)
                        .padding(.top, 12)

                    if let otherApps {
                        otherAppsRow(otherApps, hide: hide)
                            .padding(.top, 12)
                    }

                    ForEach(MealSlot.allCases) { meal in
                        mealCard(meal, summary: summary, hide: hide)
                            .padding(.top, 14)
                    }

                    weekSection(summary, targets: targets, hide: hide)
                        .padding(.top, 26)

                    howSection(targets)
                        .padding(.top, 26)

                    AsyncButton(label: "Ask Care+ about food", leadingSymbol: "sparkles", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false) {
                        openCare(.fitness(summary: summary.careText(targets: targets, person: .current), focus: .food))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 26)

                    Text("Food data: USDA FoodData Central. Indian dishes are estimated from standard recipes with USDA ingredients, so homemade portions can differ. Packaged foods: Open Food Facts (ODbL). General information, not medical advice.")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 18)
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 36)
            }
            .scrollIndicators(.hidden)
        }
        .skyBackground(.workouts)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .sheet(item: $adding) { meal in
            FoodAddSheet(meal: meal, day: logTime(meal))
                .presentationDetents([.large])
                .photoSheet(photoTheme)
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
        }
        .sheet(item: $editing) { entry in
            FoodEditSheet(entry: entry)
                .presentationDetents([.medium, .large])
                .photoSheet(photoTheme)
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
        }
        .sheet(isPresented: $picking) {
            FoodDayPicker(day: $day)
                .presentationDetents([.large])
                .photoSheet(photoTheme)
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
        }
        .sheet(isPresented: $settings) {
            FitnessSettingsSheet()
                .presentationDetents([.large])
                .photoSheet(photoTheme)
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
        }
        .task(id: day) {
            otherApps = healthSync ? await FitnessHealth.otherAppsFood(on: day) : nil
        }
        .onAppear {
            FoodDatabase.warmUp()
            FitnessCache.refresh(in: context)
            withAnimation(.spring(duration: 0.7, bounce: 0.2).delay(0.08)) { appeared = true }
        }
        .enableInjection()
    }

    // MARK: Heading and day

    private func heading(total: Nutrients, targets: FitnessTargets, hide: Bool) -> String {
        let label = Day.calendar.isDateInToday(day) ? "Today" : Day.calendar.isDateInYesterday(day) ? "Yesterday" : day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
        if hide { return "\(label)\nWhat you've eaten" }
        return "\(label)\n\(FoodText.kcal(total.calories)) of \(targets.calories.formatted()) kcal"
    }

    private var dayStrip: some View {
        let calendar = Day.calendar
        return HStack(spacing: 8) {
            Button {
                withAnimation(.snappy) { day = calendar.date(byAdding: .day, value: -1, to: day) ?? day }
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 40, height: 40)
                    .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.6)), in: Circle())
            }
            .accessibilityLabel("Previous day")
            Spacer()
            // Tap the date for the calendar: any day of the last twelve months (as Fitness History's).
            Button { picking = true } label: {
                HStack(spacing: 6) {
                    Text(day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                    Image(systemName: "calendar")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
                .font(Typography.subtext)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("\(day.formatted(.dateTime.weekday(.wide).day().month(.wide))). Pick another day")
            Spacer()
            Button {
                withAnimation(.snappy) { day = calendar.date(byAdding: .day, value: 1, to: day) ?? day }
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 40, height: 40)
                    .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.6)), in: Circle())
            }
            .disabled(calendar.isDateInToday(day))
            .opacity(calendar.isDateInToday(day) ? 0.35 : 1)
            .accessibilityLabel("Next day")
        }
        .font(Typography.subtext)
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .buttonStyle(.plain)
    }

    /// When a food added to a past day is logged: that day, at the meal's usual hour.
    private func logTime(_ meal: MealSlot) -> Date {
        let calendar = Day.calendar
        if calendar.isDateInToday(day) { return .now }
        let hour = switch meal {
        case .breakfast: 8
        case .lunch: 13
        case .snacks: 17
        case .dinner: 20
        }
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
    }

    // MARK: Pieces

    /// Fibre, sugar, salt and saturated fat for the day, each against its line.
    private func extras(total: Nutrients, targets: FitnessTargets, hide: Bool) -> some View {
        HStack(spacing: 8) {
            chip("Fibre", "\(FoodText.grams(total.fibre)) g", good: total.fibre >= Double(targets.fibre) * 0.8, goal: "aim \(targets.fibre) g")
            chip("Sugar", "\(FoodText.grams(total.sugar)) g", good: total.sugar <= Double(targets.sugarMax), goal: "under \(targets.sugarMax) g")
            chip("Sodium", "\(Int(total.sodium).formatted()) mg", good: total.sodium <= Double(targets.sodiumMax), goal: "under \(targets.sodiumMax.formatted())")
        }
    }

    private func chip(_ title: String, _ value: String, good: Bool, goal: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            Text(value)
                .font(Typography.subtext)
                .foregroundStyle(good ? (photoTheme?.cream ?? Theme.ink) : Theme.Metric.orange)
                .monospacedDigit()
            Text(goal)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .adaptiveGlass(radius: 18, shadow: false)
        .accessibilityElement(children: .combine)
    }

    private func otherAppsRow(_ other: Nutrients, hide: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "heart.fill")
                .foregroundStyle(Theme.Metric.red)
            VStack(alignment: .leading, spacing: 2) {
                Text("From other apps")
                    .font(Typography.subtext)
                Text(hide ? "\(FoodText.grams(other.protein)) g protein, from Apple Health" : "\(FoodText.kcal(other.calories)) kcal · \(FoodText.grams(other.protein)) g protein, from Apple Health")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
            Spacer()
        }
        .padding(14)
        .adaptiveGlass(radius: 20, shadow: false)
        .accessibilityElement(children: .combine)
    }

    private func mealCard(_ meal: MealSlot, summary: FitnessSummary, hide: Bool) -> some View {
        let key = Day.key(of: day)
        let entries = foods.filter { $0.day == key && $0.meal == meal }
        let total = entries.reduce(Nutrients.zero) { $0 + $1.nutrients }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: meal.symbol)
                    .foregroundStyle(FitnessStyle.calories)
                Text(meal.title)
                    .font(Typography.button)
                Spacer()
                if !entries.isEmpty, !hide {
                    Text("\(FoodText.kcal(total.calories)) kcal")
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .monospacedDigit()
                }
                Button { adding = meal } label: {
                    Image(systemName: "plus")
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.deep ?? .white))
                        .frame(width: 34, height: 34)
                        .background((photoTheme?.cream ?? Theme.ink), in: Circle())
                }
                .buttonStyle(CardButtonStyle())
                .accessibilityLabel("Add to \(meal.title.lowercased())")
            }
            if entries.isEmpty {
                Text(emptyLine(meal))
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .padding(.top, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(entries) { entry in
                        Button { editing = entry } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.name)
                                        .font(Typography.subtext)
                                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                                        .multilineTextAlignment(.leading)
                                    Text(entryLine(entry, hide: hide))
                                        .font(Typography.caption)
                                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                }
                                Spacer(minLength: 8)
                                if !hide {
                                    Text(FoodText.kcal(entry.calories))
                                        .font(Typography.subtext)
                                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                                        .monospacedDigit()
                                }
                            }
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Log again now", systemImage: "arrow.clockwise") {
                                FoodLog.again(entry.snapshot, meal: MealSlot.at(.now), on: .now, in: context)
                            }
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                withAnimation(.snappy) { FoodLog.delete(entry, in: context) }
                            }
                        }
                        if entry.id != entries.last?.id { Divider().opacity(0.5) }
                    }
                }
                .padding(.top, 6)
            }
        }
        .padding(16)
        .adaptiveGlass(radius: 24)
    }

    private func emptyLine(_ meal: MealSlot) -> String {
        switch meal {
        case .breakfast: "Nothing yet. Tap + to add breakfast."
        case .lunch: "Nothing yet. Tap + to add lunch."
        case .snacks: "Tea, fruit, a handful of nuts: tap + to add."
        case .dinner: "Nothing yet. Tap + to add dinner."
        }
    }

    private func entryLine(_ entry: FoodEntry, hide: Bool) -> String {
        var parts: [String] = []
        if !entry.portion.isEmpty { parts.append(entry.portion) }
        parts.append("\(FoodText.grams(entry.protein)) g protein")
        if entry.source == .photo { parts.append("from a photo") }
        if entry.source == .barcode { parts.append("barcode") }
        return parts.joined(separator: " · ")
    }

    // MARK: Week

    private func weekSection(_ summary: FitnessSummary, targets: FitnessTargets, hide: Bool) -> some View {
        let calendar = Day.calendar
        let today = calendar.startOfDay(for: .now)
        let days = (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        let points = days.map { (day: $0, total: summary.total(on: $0)) }
        let week = summary.average(days: 7)
        return VStack(alignment: .leading, spacing: 12) {
            Eyebrow("This week", color: photoTheme?.tone ?? FitnessStyle.deep)
            if week.days == 0 {
                Text("Log a few days and your week shows here: the average, protein and how close you came to your target.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 16) {
                        if !hide { figure(FoodText.kcal(week.nutrients.calories), "kcal a day") }
                        figure("\(FoodText.grams(week.nutrients.protein)) g", "protein a day")
                        figure("\(week.days) of 7", "days logged")
                    }
                    if !hide {
                        Chart {
                            ForEach(points, id: \.day) { point in
                                BarMark(x: .value("Day", point.day, unit: .day), y: .value("kcal", point.total.calories))
                                    .foregroundStyle(point.total.calories > Double(targets.calories) * 1.1 ? Theme.Metric.orange : FitnessStyle.accent)
                                    .cornerRadius(5)
                            }
                            RuleMark(y: .value("Target", targets.calories))
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle).opacity(0.6))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        }
                        .chartXAxis {
                            AxisMarks(values: .stride(by: .day)) { _ in
                                AxisValueLabel(format: .dateTime.weekday(.narrow)).font(Typography.caption)
                            }
                        }
                        .chartYAxis(.hidden)
                        .frame(height: 120)
                        .accessibilityLabel("Calories each day this week, against your target")
                    }
                    if summary.logStreak > 1 {
                        Label("\(summary.logStreak) days logged in a row", systemImage: "flame.fill")
                            .font(Typography.caption)
                            .foregroundStyle(FitnessStyle.calories)
                    }
                }
                .padding(16)
                .adaptiveGlass(radius: 24)
            }
        }
    }

    private func figure(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(Typography.button)
                .monospacedDigit()
            Text(label)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
        }
        .accessibilityElement(children: .combine)
    }

    /// How the target is worked out, and what would make it better.
    private func howSection(_ targets: FitnessTargets) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow("Your target", color: photoTheme?.tone ?? FitnessStyle.deep)
            VStack(alignment: .leading, spacing: 8) {
                Text(targets.customCalories ? "Your own target: \(targets.calories.formatted()) kcal." : "\(targets.how).")
                    .font(Typography.subtext)
                    .fixedSize(horizontal: false, vertical: true)
                if !targets.customCalories, targets.shift != 0 {
                    Text(targets.shift < 0
                         ? "\(abs(targets.shift)) kcal less than you burn, for your goal. It never goes under your resting burn."
                         : "\(targets.shift) kcal more than you burn, for your goal.")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Protein \(targets.protein) g\(targets.customProtein ? " (your own)" : ""), carbs \(targets.carbs) g, fat \(targets.fat) g.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                if !targets.missing.isEmpty {
                    Text("Add your \(targets.missing.joined(separator: ", ")) in Profile for a target that fits you.")
                        .font(Typography.caption)
                        .foregroundStyle(Theme.Metric.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // Why there's no calorie gap, a target under the safe floor, kidney and insulin notes, a goal weight too low.
                ForEach(targets.notes, id: \.self) { note in
                    Text(note)
                        .font(Typography.caption)
                        .foregroundStyle(note.hasPrefix("Your own target") || note.hasPrefix("Your goal of") ? Theme.Metric.orange : (photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if healthSync, let problem = FitnessHealth.problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(Typography.caption)
                        .foregroundStyle(Theme.Metric.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button("Change targets and settings") { settings = true }
                    .font(Typography.caption)
                    .foregroundStyle(photoTheme == nil ? FitnessStyle.deep : FitnessStyle.light)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .adaptiveGlass(radius: 24)
        }
    }
}

/// One logged food: change the amount or the meal, or delete it.
struct FoodEditSheet: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    @Bindable var entry: FoodEntry
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var factor: Double = 1

    var body: some View {
        let scaled = entry.nutrients.scaled(factor)
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow(entry.meal.title, color: photoTheme?.tone ?? FitnessStyle.deep)
                .padding(.top, 28)
            Text(entry.name)
                .font(Typography.cardTitle)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            Text([entry.portion, entry.source.title].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .padding(.top, 4)

            HStack {
                Text("Amount")
                    .font(Typography.subtext)
                Spacer()
                Stepper(value: $factor, in: 0.25...10, step: 0.25) {
                    Text("× \(factor.formatted(.number.precision(.fractionLength(0...2))))")
                        .font(Typography.subtext)
                        .monospacedDigit()
                }
                .fixedSize()
            }
            .padding(16)
            .adaptiveGlass(radius: 20, shadow: false)
            .padding(.top, 20)

            Text("\(FoodText.kcal(scaled.calories)) kcal · \(FoodText.grams(scaled.protein)) g protein · \(FoodText.grams(scaled.carbs)) g carbs · \(FoodText.grams(scaled.fat)) g fat")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .padding(.top, 10)

            Text("Meal")
                .font(Typography.subtext)
                .padding(.top, 20)
            SubTabs(selection: Binding(get: { entry.meal }, set: { entry.meal = $0 }), tabs: MealSlot.allCases.map { SubTab(value: $0, title: $0.title) })
                .padding(.top, 8)

            Spacer(minLength: 20)

            HStack(spacing: 10) {
                AsyncButton(label: "Delete", leadingSymbol: "trash", tone: Theme.Metric.red.opacity(0.12), ink: Theme.Metric.red, instant: true, showsLine: false) {
                    FoodLog.delete(entry, in: context)
                    dismiss()
                }
                AsyncButton(label: "Save", leadingSymbol: "checkmark", tone: (photoTheme?.cream ?? Theme.ink), stretches: true, instant: true, showsLine: false) {
                    if factor != 1 {
                        entry.nutrients = scaled
                        entry.grams *= factor
                        entry.portion = entry.portion.isEmpty ? "× \(factor.formatted(.number.precision(.fractionLength(0...2))))" : "\(entry.portion) × \(factor.formatted(.number.precision(.fractionLength(0...2))))"
                    }
                    FoodLog.update(entry, in: context)
                    dismiss()
                }
            }
            .padding(.bottom, 20)
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .padding(.horizontal, 24)
        .adaptiveGround()
    }
}

/// The Food screen's calendar: Fitness History's month cards (`FitnessMonthCard`, each day a ring of its calories
/// against the aim, dots for training and weigh-ins), this month in front and the eleven before it behind, swipe
/// for them. Tap a day to show it; days to come can't be picked.
struct FoodDayPicker: View {
    @Environment(\.photoTheme) private var photoTheme
    @Environment(\.dismiss) private var dismiss
    @Binding var day: Date
    @Query(sort: \FoodEntry.day) private var foods: [FoodEntry]
    @Query(sort: \WeightEntry.day) private var weights: [WeightEntry]
    @Query(sort: \WorkoutPlan.createdAt, order: .reverse) private var plans: [WorkoutPlan]
    @AppStorage(ProfileKeys.watchConnected) private var watchConnected = false

    var body: some View {
        let book = FitnessBook(foods: foods.map(\.snapshot), weights: weights.map(\.snapshot), logs: plans.flatMap(\.logs), watch: watchConnected)
        let calendar = Day.calendar
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Pick a day")
                            .font(Typography.heading)
                            .accessibilityAddTraits(.isHeader)
                        Text("Swipe for earlier months")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(Typography.subtext)
                            .frame(width: 40, height: 40)
                            .background((photoTheme?.cream ?? Theme.ink).opacity(0.1), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }
                HStack(spacing: 14) {
                    HStack(spacing: 6) {
                        Circle().trim(from: 0, to: 0.7).stroke(FitnessStyle.calories, lineWidth: 2.5).rotationEffect(.degrees(-90)).frame(width: 10, height: 10)
                        Text("Calories against your aim").font(Typography.caption).foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                    legend(FitnessStyle.accent, "Training")
                    legend(FitnessStyle.weight, "Weigh-in")
                }
                .padding(.top, 16)
                PeekDeck(
                    items: book.months(wholeYear: true).map(FitnessMonth.init),
                    onOpen: { _ in },
                    label: { "\($0.start.formatted(.dateTime.month(.wide).year())). Swipe for other months." },
                    tint: { _ in FitnessStyle.deep }
                ) { month, _, _ in
                    FitnessMonthCard(month: month.start, book: book, onOpen: { _ in }, picked: day) { picked in
                        withAnimation(.snappy) { day = calendar.startOfDay(for: picked) }
                        dismiss()
                    }
                }
                .padding(.top, 18)
                if !calendar.isDateInToday(day) {
                    Button {
                        withAnimation(.snappy) { day = calendar.startOfDay(for: .now) }
                        dismiss()
                    } label: {
                        Label("Back to today", systemImage: "arrow.uturn.backward")
                            .font(Typography.subtext)
                            .foregroundStyle(photoTheme?.deep ?? .white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(photoTheme?.cream ?? Theme.ink, in: Capsule())
                    }
                    .buttonStyle(CardButtonStyle())
                    .padding(.top, 28)
                }
            }
            .foregroundStyle(photoTheme?.cream ?? Theme.ink)
            .padding(24)
        }
        .scrollIndicators(.hidden)
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(Typography.caption).foregroundStyle((photoTheme?.soft ?? Theme.subtle))
        }
    }
}
