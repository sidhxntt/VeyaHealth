import Charts
import Inject
import SwiftData
import SwiftUI

/// Fitness history (My Fitness), in two tabs on a floating navbar (as Daily Metrics'):
/// **Overview**, charts of food, protein, training, weight and steps over 2 weeks, 4 weeks or 3 months; and
/// **Weeks**, a calendar of the months, a row a week (each day a ring of its calories against the target, with a
/// dot for training and one for a weigh-in), where tapping a week opens it (`FitnessWeekView`).
/// See DESIGN.md › My Fitness › History.
struct FitnessHistoryView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    enum Tab: String, CaseIterable, Identifiable {
        case overview, weeks
        var id: Self { self }
        var title: String { self == .overview ? "Overview" : "Weeks" }
        var icon: String { self == .overview ? "chart.bar.xaxis" : "calendar" }
        var color: Color { self == .overview ? Theme.ink : FitnessStyle.deep }
    }

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openCare) private var openCare
    @Query(sort: \FoodEntry.day) private var foods: [FoodEntry]
    @Query(sort: \WeightEntry.day) private var weights: [WeightEntry]
    @Query(sort: \WorkoutPlan.createdAt, order: .reverse) private var plans: [WorkoutPlan]
    @AppStorage(ProfileKeys.watchConnected) private var watchConnected = false

    @State private var tab: Tab = .overview
    @State private var range = 30
    @State private var openWeek: FitnessWeek?

    var body: some View {
        let book = FitnessBook(foods: foods.map(\.snapshot), weights: weights.map(\.snapshot), logs: plans.flatMap(\.logs), watch: watchConnected)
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
            }
            .padding(.horizontal, ScreenLayout.margin)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow("Fitness history", color: photoTheme?.tone ?? FitnessStyle.deep)
                    switch tab {
                    case .overview: overview(book).transition(.opacity)
                    case .weeks: weeks(book).transition(.opacity)
                    }
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HistoryNavBar(selection: $tab)
        }
        .navigationDestination(item: $openWeek) { week in
            // A destination takes its environment from the navigation stack, not from this screen: hand the
            // week the photograph this screen stands on, so it stands on it too (5 Dec).
            FitnessWeekView(start: week.start)
                .environment(\.photoTheme, photoTheme)
        }
        .skyBackground(.workouts)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .enableInjection()
    }

    // MARK: Overview

    @ViewBuilder
    private func overview(_ book: FitnessBook) -> some View {
        let targets = FitnessTargets.today
        let days = book.days(endingToday: range)
        let stats = book.stats(days)
        let domain = (days.first?.day ?? .now)...(days.last.map { Day.calendar.date(byAdding: .day, value: 1, to: $0.day) ?? $0.day } ?? .now)
        SplitHeading("Overview\nThe last \(Self.ranges.first { $0.days == range }?.long ?? "month")")
            .padding(.top, 6)

        HStack(spacing: 8) {
            ForEach(Self.ranges, id: \.days) { item in
                let value = item.days
                Button { withAnimation(.snappy) { range = value } } label: {
                    Text(item.title)
                        .font(Typography.caption)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .foregroundStyle(range == value ? (photoTheme?.deep ?? .white) : (photoTheme?.cream ?? Theme.ink))
                        .background(range == value ? (photoTheme?.cream ?? Theme.ink) : (photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.6)), in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(range == value ? 0 : 0.8), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(range == value ? .isSelected : [])
            }
        }
        .padding(.top, 16)
        .sensoryFeedback(.selection, trigger: range)

        FitnessStatGrid(stats: stats, targets: targets, watch: book.watch)
            .padding(.top, 14)

        chartCard("Calories a day", line: stats.loggedDays > 0 ? "\(FoodText.kcal(stats.food.calories)) kcal on average, aim \(targets.calories.formatted())" : "Log food to see your days here") {
            Chart {
                ForEach(days.filter(\.logged)) { d in
                    BarMark(x: .value("Day", d.day, unit: .day), y: .value("kcal", d.food.calories))
                        .foregroundStyle(d.food.calories > Double(targets.calories) * 1.1 ? FitnessStyle.calories : FitnessStyle.calories.opacity(0.55))
                        .cornerRadius(3)
                }
                RuleMark(y: .value("Aim", targets.calories))
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink).opacity(0.45))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("Aim \(targets.calories.formatted())").font(Typography.caption).foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
            }
            .chartXScale(domain: domain)
            .chartXAxis { dayAxis(range) }
            .frame(height: 170)
        }

        chartCard("Protein a day", line: stats.loggedDays > 0 ? "\(FoodText.grams(stats.food.protein)) g on average, aim \(targets.protein) g" : "Log food to see your protein") {
            Chart {
                // Not today while it's still being eaten: a part-day drew the line down to nearly nothing (18 Dec).
                ForEach(days.filter { $0.logged && !Day.calendar.isDateInToday($0.day) }) { d in
                    LineMark(x: .value("Day", d.day, unit: .day), y: .value("g", d.food.protein))
                        .foregroundStyle(FitnessStyle.protein)
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    PointMark(x: .value("Day", d.day, unit: .day), y: .value("g", d.food.protein))
                        .foregroundStyle(FitnessStyle.protein)
                        .symbolSize(24)
                }
                RuleMark(y: .value("Aim", targets.protein))
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink).opacity(0.45))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .chartXScale(domain: domain)
            .chartXAxis { dayAxis(range) }
            .frame(height: 150)
        }

        if stats.loggedDays > 0 {
            chartCard("Where the calories came from", line: "Average of the days you logged") {
                MacroSplit(food: stats.food)
            }
        }

        let weekStarts = book.weekStarts(covering: days)
        chartCard("Training", line: "\(stats.sessions) session\(stats.sessions == 1 ? "" : "s") done, by week") {
            Chart {
                ForEach(weekStarts, id: \.self) { start in
                    // Weeks start on Monday here, as everywhere in My Fitness and in History's reports, whatever the
                    // phone's week is (the bars and their dates sat on Sundays, 18 Dec).
                    BarMark(x: .value("Week", start, unit: .weekOfYear, calendar: book.calendar), y: .value("Sessions", book.sessions(inWeek: start)))
                        .foregroundStyle(photoTheme == nil ? FitnessStyle.accent : FitnessStyle.light)
                        .cornerRadius(4)
                }
            }
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
            .chartXAxis {
                AxisMarks(values: .stride(by: .weekOfYear, count: range <= 30 ? 1 : range <= 90 ? 3 : 6, calendar: book.calendar)) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated)).font(Typography.caption)
                }
            }
            .frame(height: 130)
        }

        let firstDay = days.first?.day ?? .now
        let trend = book.summary.trend.filter { $0.day >= firstDay }
        if !trend.isEmpty {
            let low = (trend.map(\.kg).min() ?? 60) - 1.5
            let high = (trend.map(\.kg).max() ?? 70) + 1.5
            chartCard("Weight", line: stats.weightChange.map { "\(signed($0)) on the trend" } ?? "One weigh-in so far") {
                Chart {
                    ForEach(book.summary.weights.filter { $0.day >= firstDay }, id: \.day) { w in
                        PointMark(x: .value("Day", w.day), y: .value("kg", w.kg))
                            .foregroundStyle(FitnessStyle.weight.opacity(0.45))
                            .symbolSize(28)
                    }
                    ForEach(trend, id: \.day) { p in
                        LineMark(x: .value("Day", p.day), y: .value("Trend", p.kg))
                            .foregroundStyle(FitnessStyle.weight)
                            .interpolationMethod(.catmullRom)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    }
                }
                .chartYScale(domain: low...high)
                .chartXScale(domain: domain)
                .chartXAxis { dayAxis(range) }
                .frame(height: 150)
            }
        }

        if book.watch, let steps = stats.steps {
            chartCard("Steps a day", line: "\(Int(steps).formatted()) on average" + (MetricsData.shared.isSample ? " · sample numbers, not yours" : "")) {
                Chart {
                    ForEach(days.filter { ($0.steps ?? 0) > 0 }) { d in
                        BarMark(x: .value("Day", d.day, unit: .day), y: .value("Steps", d.steps ?? 0))
                            .foregroundStyle(Theme.Depth.activity.base.opacity(0.75))
                            .cornerRadius(3)
                    }
                    RuleMark(y: .value("Average", steps))
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink).opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                .chartXScale(domain: domain)
                .chartXAxis { dayAxis(range) }
                .frame(height: 140)
            }
        }

        AsyncButton(label: "Ask Care+ how it's going", leadingSymbol: "sparkles", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false) {
            let text = book.weekStarts(covering: book.days(endingToday: 30)).reversed().map { book.describeWeek($0) }.joined(separator: "; ")
            openCare(.fitness(summary: book.summary.careText(targets: targets, person: .current) + "; weeks: " + text, focus: .general))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
    }

    private func chartCard(_ title: String, line: String, @ViewBuilder _ chart: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Typography.subtext)
            Text(line)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            chart()
                .padding(.top, 10)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 24)
        .padding(.top, 12)
    }

    /// The Overview's ranges: the pills, in days.
    static let ranges: [(days: Int, title: String, long: String)] = [
        (14, "2 weeks", "2 weeks"), (30, "1 month", "month"), (90, "3 months", "3 months"), (182, "6 months", "6 months"),
    ]

    private func dayAxis(_ range: Int) -> some AxisContent {
        AxisMarks(values: .stride(by: .day, count: range <= 14 ? 3 : range <= 30 ? 7 : range <= 90 ? 21 : 42)) { _ in
            AxisGridLine()
            AxisValueLabel(format: .dateTime.day().month(.abbreviated)).font(Typography.caption)
        }
    }

    // MARK: Weeks

    @ViewBuilder
    private func weeks(_ book: FitnessBook) -> some View {
        SplitHeading("Weeks\nTap a week to open it")
            .padding(.top, 6)
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                Circle().trim(from: 0, to: 0.7).stroke(FitnessStyle.calories, lineWidth: 2.5).rotationEffect(.degrees(-90)).frame(width: 10, height: 10)
                Text("Calories against your aim").font(Typography.caption).foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
            legendDot(FitnessStyle.accent, "Training")
            legendDot(FitnessStyle.weight, "Weigh-in")
        }
        .padding(.top, 14)
        // The months as a stack of cards (as Home's My Health and My Fitness): this month in front, swipe
        // sideways for the months before; tap a week in the front card to open it.
        PeekDeck(
            items: book.months().map(FitnessMonth.init),
            onOpen: { _ in },
            label: { "\($0.start.formatted(.dateTime.month(.wide).year())). Swipe for other months." },
            tint: { _ in FitnessStyle.deep }
        ) { month, _, _ in
            FitnessMonthCard(month: month.start, book: book) { start in openWeek = FitnessWeek(start: start) }
        }
        .padding(.top, 18)
    }

    private func legendDot(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(Typography.caption).foregroundStyle((photoTheme?.soft ?? Theme.subtle))
        }
    }

    private func signed(_ value: Double) -> String {
        abs(value) < 0.05 ? "±0 kg" : "\(value > 0 ? "+" : "−")\(FoodText.kg(abs(value))) kg"
    }
}

/// A month of the Weeks tab's stack.
struct FitnessMonth: Identifiable {
    let start: Date
    var id: Date { start }
}

/// The week a row of the calendar opens.
struct FitnessWeek: Hashable, Identifiable {
    let start: Date
    var id: Date { start }
}

// MARK: - The numbers

/// One day of My Fitness: what was eaten, training done, a weigh-in and steps.
struct FitnessDay: Identifiable {
    let day: Date
    let food: Nutrients
    let logged: Bool
    let sessions: Int
    let weight: Double?
    let steps: Double?
    var id: Date { day }
}

/// Totals for a run of days.
struct FitnessStats {
    /// The average of the days with food logged.
    let food: Nutrients
    let loggedDays: Int
    let sessions: Int
    /// The trend's change across the days (kg), nil without two weigh-ins in them.
    let weightChange: Double?
    /// Steps a day on the days the watch counted.
    let steps: Double?
}

/// Reads the food log, weigh-ins, workout logs and the watch's steps a day at a time (weeks start on Monday).
@MainActor
struct FitnessBook {
    let summary: FitnessSummary
    let watch: Bool
    private let sessionsByDay: [Date: Int]
    /// Food and weigh-ins filed by day once (5 Dec: the month cards read hundreds of days, each a scan of the logs).
    private let foodByDay: [Date: Nutrients]
    private let weightByDay: [Date: Double]
    /// Gregorian, the phone's zone, weeks from Monday.
    let calendar: Calendar

    init(foods: [FoodSnap], weights: [WeightSnap], logs: [WorkoutLog], watch: Bool) {
        var c = Day.calendar
        c.firstWeekday = 2
        calendar = c
        summary = FitnessSummary(foods: foods, weights: weights)
        self.watch = watch
        var sessions: [Date: Int] = [:]
        for log in logs where log.done { sessions[Day.local(log.day, calendar: c), default: 0] += 1 }
        sessionsByDay = sessions
        var food: [Date: Nutrients] = [:]
        for entry in foods {
            let key = c.startOfDay(for: entry.day)
            food[key] = (food[key] ?? .zero) + entry.nutrients
        }
        foodByDay = food
        var weight: [Date: Double] = [:]
        // The last weigh-in of a day, as before.
        for entry in weights.sorted(by: { $0.day < $1.day }) { weight[c.startOfDay(for: entry.day)] = entry.kg }
        weightByDay = weight
    }

    func day(_ date: Date) -> FitnessDay {
        let start = calendar.startOfDay(for: date)
        let eaten = foodByDay[start]
        var steps: Double?
        if watch, start <= calendar.startOfDay(for: .now) {
            let value = MetricsData.shared.day(start).steps
            steps = value > 0 ? value : nil
        }
        return FitnessDay(day: start, food: eaten ?? .zero, logged: eaten != nil,
                          sessions: sessionsByDay[start] ?? 0, weight: weightByDay[start], steps: steps)
    }

    /// `count` days ending today, oldest first.
    func days(endingToday count: Int) -> [FitnessDay] {
        let today = calendar.startOfDay(for: .now)
        return (0..<count).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }.map(day)
    }

    func week(_ start: Date) -> [FitnessDay] {
        (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }.map(day)
    }

    func stats(_ days: [FitnessDay]) -> FitnessStats {
        let logged = days.filter(\.logged)
        let food = logged.isEmpty ? Nutrients.zero : logged.reduce(Nutrients.zero) { $0 + $1.food }.scaled(1 / Double(logged.count))
        let first = days.first?.day ?? .now
        let end = days.last.flatMap { calendar.date(byAdding: .day, value: 1, to: $0.day) } ?? .now
        let trend = summary.trend.filter { $0.day >= first && $0.day < end }
        let change: Double? = trend.count >= 2 ? (trend.last?.kg ?? 0) - (trend.first?.kg ?? 0) : nil
        let steps = days.compactMap(\.steps)
        return FitnessStats(food: food, loggedDays: logged.count, sessions: days.reduce(0) { $0 + $1.sessions }, weightChange: change,
                            steps: steps.isEmpty ? nil : steps.reduce(0, +) / Double(steps.count))
    }

    func weekStart(_ date: Date) -> Date { calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date) }

    func weekStarts(covering days: [FitnessDay]) -> [Date] {
        Array(Set(days.map { weekStart($0.day) })).sorted()
    }

    func sessions(inWeek start: Date) -> Int { week(start).reduce(0) { $0 + $1.sessions } }

    /// The months to show, newest first: back to the first thing logged (at most a year), at least the last 3.
    /// `wholeYear`: always this month and the eleven before (the Food screen's day picker).
    func months(wholeYear: Bool = false) -> [Date] {
        let thisMonth = calendar.dateInterval(of: .month, for: .now)?.start ?? .now
        let firsts = [summary.foods.first?.day, summary.weights.first?.day].compactMap { $0 }
        let earliest = firsts.min().flatMap { calendar.dateInterval(of: .month, for: $0)?.start } ?? thisMonth
        let back = wholeYear ? 11 : max(2, min(11, calendar.dateComponents([.month], from: earliest, to: thisMonth).month ?? 2))
        return (0...back).compactMap { calendar.date(byAdding: .month, value: -$0, to: thisMonth) }
    }

    /// The weeks (their Mondays) with days in a month.
    func weeks(in month: Date) -> [Date] {
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return [] }
        var out: [Date] = []
        var start = weekStart(interval.start)
        while start < interval.end {
            out.append(start)
            start = calendar.date(byAdding: .day, value: 7, to: start) ?? interval.end
        }
        return out
    }

    func describeWeek(_ start: Date) -> String {
        let s = stats(week(start))
        return "week of \(start.formatted(.dateTime.day().month(.abbreviated))): \(s.sessions) sessions, "
            + (s.loggedDays > 0 ? "\(Int(s.food.calories)) kcal and \(Int(s.food.protein)) g protein a day over \(s.loggedDays) logged days" : "no food logged")
            + (s.weightChange.map { ", weight \($0 >= 0 ? "+" : "")\(FoodText.kg($0)) kg" } ?? "")
    }
}

// MARK: - Pieces

/// Four tiles: calories and protein a day against their aims, sessions, and the weight trend (steps with a watch).
struct FitnessStatGrid: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let stats: FitnessStats
    let targets: FitnessTargets
    let watch: Bool

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            tile("Calories a day", stats.loggedDays > 0 ? FoodText.kcal(stats.food.calories) : "–", "kcal",
                 stats.loggedDays > 0 ? "\(stats.loggedDays) day\(stats.loggedDays == 1 ? "" : "s") · aim \(targets.calories.formatted())" : "Nothing logged",
                 "fork.knife", FitnessStyle.calories)
            tile("Protein a day", stats.loggedDays > 0 ? FoodText.grams(stats.food.protein) : "–", "g", "aim \(targets.protein) g", "bolt.heart.fill", FitnessStyle.protein)
            tile("Training", "\(stats.sessions)", stats.sessions == 1 ? "session" : "sessions", "done", "figure.strengthtraining.traditional", FitnessStyle.accent)
            if watch, let steps = stats.steps {
                tile("Steps a day", Int(steps).formatted(), "", "on average", "figure.walk", Theme.Depth.activity.base)
            } else {
                tile("Weight", stats.weightChange.map { $0.magnitude < 0.05 ? "±0" : "\($0 > 0 ? "+" : "−")\(FoodText.kg(abs($0)))" } ?? "–", "kg",
                     stats.weightChange == nil ? "No trend yet" : "on the trend", "scalemass.fill", FitnessStyle.weight)
            }
        }
    }

    private func tile(_ label: String, _ value: String, _ unit: String, _ note: String, _ symbol: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(Typography.caption)
                    .foregroundStyle(tint)
                    .frame(width: 24, height: 24)
                    .background(tint.opacity(0.15), in: Circle())
                Text(label)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(Typography.numeral(28))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
                Text(unit)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
            Text(note)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 20, shadow: false)
        .accessibilityElement(children: .combine)
    }
}

/// Protein, carbs and fat as shares of the calories: one bar and its key.
struct MacroSplit: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let food: Nutrients

    var body: some View {
        let parts: [(name: String, kcal: Double, color: Color)] = [
            ("Protein", food.protein * 4, FitnessStyle.protein),
            ("Carbs", food.carbs * 4, FitnessStyle.carbs),
            ("Fat", food.fat * 9, FitnessStyle.fat),
        ]
        let total = max(1, parts.reduce(0) { $0 + $1.kcal })
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { g in
                HStack(spacing: 3) {
                    ForEach(parts, id: \.name) { part in
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(part.color)
                            .frame(width: max(4, (g.size.width - 6) * part.kcal / total))
                    }
                }
            }
            .frame(height: 16)
            HStack(spacing: 14) {
                ForEach(parts, id: \.name) { part in
                    HStack(spacing: 6) {
                        Circle().fill(part.color).frame(width: 8, height: 8)
                        Text("\(part.name) \(Int((part.kcal / total * 100).rounded()))%")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A month as a calendar, a row a week: each day a ring of its calories against the aim, a green dot for training
/// and a blue one for a weigh-in. Tapping a week opens it; weeks still to come can't be opened. With `onPickDay`
/// (the Food screen's day picker) each day is tapped instead, the picked one filled, and days to come can't be.
struct FitnessMonthCard: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let month: Date
    let book: FitnessBook
    let onOpen: (Date) -> Void
    /// The day shown, when picking one.
    var picked: Date? = nil
    /// Picks a day (a day a tap) instead of opening weeks.
    var onPickDay: ((Date) -> Void)? = nil

    private static let letters = ["M", "T", "W", "T", "F", "S", "S"]

    var body: some View {
        let calendar = Day.calendar
        let aim = Double(FitnessTargets.today.calories)
        let today = calendar.startOfDay(for: .now)
        let starts = book.weeks(in: month)
        // Each week's days read once, for the header and the rows (5 Dec: lag).
        let weeks = Dictionary(uniqueKeysWithValues: starts.map { ($0, book.week($0)) })
        let inMonth = starts.flatMap { weeks[$0] ?? [] }.filter { calendar.isDate($0.day, equalTo: month, toGranularity: .month) }
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(month.formatted(.dateTime.month(.wide).year()))
                    .font(Typography.subtext)
                Spacer()
                Text("\(inMonth.filter(\.logged).count) days logged · \(inMonth.reduce(0) { $0 + $1.sessions }) sessions")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
            HStack(spacing: 0) {
                ForEach(Self.letters.indices, id: \.self) { i in
                    Text(Self.letters[i])
                        .font(Typography.eyebrow)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .frame(maxWidth: .infinity)
                }
                if onPickDay == nil { Color.clear.frame(width: 18) }
            }
            if let onPickDay {
                ForEach(starts, id: \.self) { start in
                    HStack(spacing: 0) {
                        ForEach(weeks[start] ?? []) { d in
                            let isPicked = picked.map { calendar.isDate($0, inSameDayAs: d.day) } ?? false
                            Button { onPickDay(d.day) } label: {
                                dayCell(d, inMonth: calendar.isDate(d.day, equalTo: month, toGranularity: .month), aim: aim, today: today)
                                    .background {
                                        if isPicked { Circle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.16)).frame(width: 42, height: 42).offset(y: -4) }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(d.day > today)
                            .opacity(d.day > today ? 0.45 : 1)
                            .accessibilityLabel(d.day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                            .accessibilityValue(d.logged ? "\(FoodText.kcal(d.food.calories)) kcal" : "Nothing logged")
                            .accessibilityAddTraits(isPicked ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 6)
                }
            } else {
            ForEach(starts, id: \.self) { start in
                let future = start > today
                Button { onOpen(start) } label: {
                    HStack(spacing: 0) {
                        ForEach(weeks[start] ?? []) { d in
                            dayCell(d, inMonth: calendar.isDate(d.day, equalTo: month, toGranularity: .month), aim: aim, today: today)
                                .frame(maxWidth: .infinity)
                        }
                        Image(systemName: "chevron.right")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .frame(width: 18)
                    }
                    .padding(.vertical, 6)
                    .background(start == book.weekStart(today) ? (photoTheme.map { $0.cream.opacity(0.08) } ?? FitnessStyle.light.opacity(0.28)) : .clear,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(CardButtonStyle())
                .disabled(future)
                .opacity(future ? 0.45 : 1)
                .accessibilityLabel("Week of \(start.formatted(.dateTime.day().month(.wide)))")
                .accessibilityValue(book.describeWeek(start))
                .accessibilityHint("Opens the week")
            }
            }
            // Always six rows tall, so the cards of the stack line up.
            ForEach(0..<max(0, 6 - starts.count), id: \.self) { _ in
                Color.clear.frame(height: 54).accessibilityHidden(true)
            }
        }
        .padding(16)
        .background {
            // On a photograph: an opaque card of the photograph's deep shade lit a little by its light (the
            // cards stack, so the ones behind mustn't show through), a faint edge of the light. Not white paper.
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(photoTheme.map { $0.deep.mix(with: $0.cream, by: 0.1) } ?? Color(hex: 0xFAF9F7))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(photoTheme.map { $0.cream.opacity(0.16) } ?? .white, lineWidth: 1))
                .shadow(color: (photoTheme?.deep ?? Theme.ink).opacity(photoTheme == nil ? 0.08 : 0.3), radius: 16, y: 10)
        }
    }

    private func dayCell(_ d: FitnessDay, inMonth: Bool, aim: Double, today: Date) -> some View {
        let share = d.logged && aim > 0 ? min(1, d.food.calories / aim) : 0
        return VStack(spacing: 3) {
            ZStack {
                Circle().stroke((photoTheme?.cream ?? Theme.ink).opacity(inMonth ? 0.08 : 0.04), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: share)
                    .stroke(d.food.calories > aim * 1.1 ? FitnessStyle.calories : FitnessStyle.calories.opacity(0.7),
                            style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Day.calendar.component(.day, from: d.day))")
                    .font(Typography.caption)
                    .foregroundStyle(inMonth ? (photoTheme?.cream ?? Theme.ink) : (photoTheme?.soft ?? Theme.subtle).opacity(0.5))
            }
            .frame(width: 34, height: 34)
            .overlay {
                if d.day == today { Circle().strokeBorder((photoTheme?.cream ?? Theme.ink), lineWidth: 1).padding(-3) }
            }
            HStack(spacing: 3) {
                Circle().fill(FitnessStyle.accent).frame(width: 5, height: 5).opacity(d.sessions > 0 ? 1 : 0)
                Circle().fill(FitnessStyle.weight).frame(width: 5, height: 5).opacity(d.weight != nil ? 1 : 0)
            }
        }
        .opacity(inMonth ? 1 : 0.55)
    }
}

/// The floating navbar along the bottom (Daily Metrics' style): the current tab a pill with its name.
private struct HistoryNavBar: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    @Binding var selection: FitnessHistoryView.Tab
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(FitnessHistoryView.Tab.allCases) { tab in
                let isOn = tab == selection
                Button {
                    withAnimation(.spring(duration: 0.35, bounce: 0.2)) { selection = tab }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: tab.icon).font(Typography.subtext)
                        if isOn {
                            Text(tab.title)
                                .font(Typography.caption)
                                .fixedSize()
                        }
                    }
                    .foregroundStyle(isOn ? (photoTheme?.deep ?? Color.white) : (photoTheme?.cream ?? Theme.ink).opacity(0.55))
                    .padding(.horizontal, isOn ? 16 : 12)
                    .frame(height: 48)
                    .background {
                        if isOn {
                            Capsule().fill(photoTheme?.cream ?? tab.color).matchedGeometryEffect(id: "pill", in: namespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 64)
        .background {
            // On a photograph: the photograph's glass, the picked tab cream with deep words (no green, no white).
            Capsule()
                .fill(photoTheme.map { $0.deep.opacity(0.35) } ?? .white.opacity(0.55))
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(photoTheme.map { $0.cream.opacity(0.16) } ?? .white.opacity(0.75), lineWidth: 1))
                .shadow(color: (photoTheme?.deep ?? Theme.ink).opacity(0.16), radius: 20, y: 14)
        }
        .fixedSize(horizontal: true, vertical: false)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 4)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

// MARK: - A week

/// One week in detail: its numbers against the aims, calories and protein day by day, and each day's food,
/// training, weigh-in and steps. The arrows step to the week before or after.
struct FitnessWeekView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    @State var start: Date

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openCare) private var openCare
    @Query(sort: \FoodEntry.day) private var foods: [FoodEntry]
    @Query(sort: \WeightEntry.day) private var weights: [WeightEntry]
    @Query(sort: \WorkoutPlan.createdAt, order: .reverse) private var plans: [WorkoutPlan]
    @AppStorage(ProfileKeys.watchConnected) private var watchConnected = false

    var body: some View {
        let book = FitnessBook(foods: foods.map(\.snapshot), weights: weights.map(\.snapshot), logs: plans.flatMap(\.logs), watch: watchConnected)
        let days = book.week(start)
        let stats = book.stats(days)
        let targets = FitnessTargets.today
        let end = Day.calendar.date(byAdding: .day, value: 6, to: start) ?? start
        let thisWeek = book.weekStart(.now)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { dismiss() } label: {
                    Image(systemName: "arrow.left")
                        .font(Typography.button)
                        .frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Spacer()
                stepButton("chevron.left", "Week before", enabled: true) { move(-1) }
                stepButton("chevron.right", "Week after", enabled: start < thisWeek) { move(1) }
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(.horizontal, ScreenLayout.margin)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow(start == thisWeek ? "This week" : "Week", color: photoTheme?.tone ?? FitnessStyle.deep)
                    SplitHeading("\(start.formatted(.dateTime.day().month(.abbreviated))) – \(end.formatted(.dateTime.day().month(.abbreviated)))\n"
                        + "\(stats.sessions) session\(stats.sessions == 1 ? "" : "s") · "
                        + (stats.loggedDays > 0 ? "\(FoodText.kcal(stats.food.calories)) kcal a day" : "no food logged"))
                        .padding(.top, 6)

                    FitnessStatGrid(stats: stats, targets: targets, watch: watchConnected)
                        .padding(.top, 16)

                    card("Calories and protein, day by day") {
                        Chart {
                            ForEach(days) { d in
                                BarMark(x: .value("Day", d.day, unit: .day), y: .value("kcal", d.food.calories))
                                    .foregroundStyle(d.food.calories > Double(targets.calories) * 1.1 ? FitnessStyle.calories : FitnessStyle.calories.opacity(0.55))
                                    .cornerRadius(4)
                            }
                            RuleMark(y: .value("Aim", targets.calories))
                                .foregroundStyle((photoTheme?.cream ?? Theme.ink).opacity(0.45))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        }
                        .chartXAxis { weekdayAxis }
                        .frame(height: 150)
                        Chart {
                            ForEach(days) { d in
                                BarMark(x: .value("Day", d.day, unit: .day), y: .value("g", d.food.protein))
                                    .foregroundStyle(FitnessStyle.protein.opacity(0.8))
                                    .cornerRadius(4)
                            }
                            RuleMark(y: .value("Aim", targets.protein))
                                .foregroundStyle((photoTheme?.cream ?? Theme.ink).opacity(0.45))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        }
                        .chartXAxis { weekdayAxis }
                        .frame(height: 110)
                        .padding(.top, 14)
                        HStack(spacing: 14) {
                            key(FitnessStyle.calories, "Calories (aim \(targets.calories.formatted()))")
                            key(FitnessStyle.protein, "Protein (aim \(targets.protein) g)")
                        }
                        .padding(.top, 10)
                    }

                    if stats.loggedDays > 0 {
                        card("Where the calories came from") { MacroSplit(food: stats.food) }
                    }

                    card("Day by day") {
                        VStack(spacing: 0) {
                            ForEach(days) { d in
                                dayRow(d)
                                if d.id != days.last?.id { Rectangle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.08)).frame(height: 1) }
                            }
                        }
                    }

                    AsyncButton(label: "Ask Care+ about this week", leadingSymbol: "sparkles", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false) {
                        openCare(.fitness(summary: book.summary.careText(targets: targets, person: .current) + "; " + book.describeWeek(start), focus: .general))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 24)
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
        .sensoryFeedback(.selection, trigger: start)
    }

    private var weekdayAxis: some AxisContent {
        AxisMarks(values: .stride(by: .day)) { _ in
            AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true).font(Typography.caption)
        }
    }

    private func move(_ by: Int) {
        guard let next = Day.calendar.date(byAdding: .day, value: 7 * by, to: start) else { return }
        withAnimation(.snappy) { start = next }
    }

    private func stepButton(_ symbol: String, _ label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Typography.subtext)
                .frame(width: 40, height: 40)
                .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.6)), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }

    private func card(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(Typography.subtext).padding(.bottom, 10)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 24)
        .padding(.top, 12)
    }

    private func key(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(Typography.caption).foregroundStyle((photoTheme?.soft ?? Theme.subtle))
        }
    }

    private func dayRow(_ d: FitnessDay) -> some View {
        let future = d.day > Day.calendar.startOfDay(for: .now)
        let extras = [d.sessions > 0 ? "\(d.sessions) session\(d.sessions == 1 ? "" : "s")" : nil,
                      d.weight.map { "\(FoodText.kg($0)) kg" },
                      d.steps.map { "\(Int($0).formatted()) steps" }].compactMap { $0 }
        return HStack(alignment: .center, spacing: 12) {
            VStack(spacing: 0) {
                Text(d.day.formatted(.dateTime.weekday(.abbreviated)))
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                Text(d.day.formatted(.dateTime.day()))
                    .font(Typography.subtext)
            }
            .frame(width: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(future ? "Still to come" : d.logged ? "\(FoodText.kcal(d.food.calories)) kcal · \(FoodText.grams(d.food.protein)) g protein" : "No food logged")
                    .font(Typography.subtext)
                    .foregroundStyle(d.logged ? (photoTheme?.cream ?? Theme.ink) : (photoTheme?.soft ?? Theme.subtle))
                if !extras.isEmpty {
                    Text(extras.joined(separator: " · "))
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
            }
            Spacer(minLength: 0)
            if d.sessions > 0 {
                Image(systemName: "figure.strengthtraining.traditional")
                    .font(Typography.caption)
                    .foregroundStyle(photoTheme == nil ? FitnessStyle.accent : FitnessStyle.light)
                    .frame(width: 26, height: 26)
                    .background(FitnessStyle.accent.opacity(0.15), in: Circle())
            }
        }
        .padding(.vertical, 10)
        .opacity(future ? 0.5 : 1)
        .accessibilityElement(children: .combine)
    }
}
