import Charts
import Inject
import SwiftData
import SwiftUI

/// Weight and Body (My Fitness): weigh-ins and their smoothed trend, progress to the goal weight,
/// BMI and waist, and Care+. Weigh-ins from a smart scale come in from Apple Health when it's on.
/// See DESIGN.md › My Fitness › Weight and Body.
struct WeightView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.openCare) private var openCare
    @Query(sort: \WeightEntry.day) private var weights: [WeightEntry]
    @Query(sort: \FoodEntry.day) private var foods: [FoodEntry]
    @AppStorage(HealthDetails.key) private var detailsJSON = ""
    @AppStorage(ProfileKeys.heightCm) private var heightCm = 0
    private let profileWatch = ProfileWatch()

    @State private var logging = false
    @State private var settings = false
    @State private var range: Range = .month
    /// The day tapped on the weigh-in calendar (nil: the latest weigh-in's).
    @State private var pickedDay: Date?

    enum Range: Hashable { case month, quarter, year }

    var body: some View {
        let _ = profileWatch.stamp
        let summary = FitnessSummary(foods: foods.map(\.snapshot), weights: weights.map(\.snapshot))
        let person = UserProfile.current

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
                Button { settings = true } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(Typography.button)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .frame(width: 44, height: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Goal and settings")
            }
            .padding(.horizontal, ScreenLayout.margin)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow("Weight and body", color: photoTheme?.tone ?? FitnessStyle.deep)
                    SplitHeading(heading(summary))
                        .padding(.top, 6)

                    hero(summary, person: person)
                        .padding(.top, 18)

                    AsyncButton(label: "Log a weigh-in", leadingSymbol: "scalemass.fill", tone: (photoTheme?.cream ?? Theme.ink), stretches: true, instant: true, showsLine: false) {
                        logging = true
                    }
                    .padding(.top, 14)

                    if summary.weights.count > 1 {
                        chart(summary)
                            .padding(.top, 24)
                    }

                    bodySection(summary, person: person)
                        .padding(.top, 24)

                    historyList
                        .padding(.top, 24)

                    AsyncButton(label: "Ask Care+ about weight", leadingSymbol: "sparkles", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false) {
                        openCare(.fitness(summary: summary.careText(targets: FitnessTargets.today, person: person), focus: .weight))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 26)

                    Text("Weigh yourself at the same time each day, ideally in the morning. Day-to-day changes are mostly water; the trend line smooths them out.")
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
        .sheet(isPresented: $logging) {
            WeightLogSheet(last: summary.latestWeight)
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
        .task {
            await FoodLog.importWeights(in: context)
        }
        .enableInjection()
    }

    private func heading(_ summary: FitnessSummary) -> String {
        guard let latest = summary.latestWeight else { return "No weigh-ins yet\nLog one to start your trend" }
        return "\(FoodText.kg(latest.kg)) kg\non \(latest.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))"
    }

    private func hero(_ summary: FitnessSummary, person: UserProfile) -> some View {
        let goal = person.details.goalWeightKg
        let trendNow = summary.trend.last?.kg
        let start = summary.weights.first?.kg
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                figure(summary.trendChange(days: 7).map(signed) ?? "–", "this week")
                figure(summary.trendChange(days: 28).map(signed) ?? "–", "4 weeks")
                figure(trendNow.map { "\(FoodText.kg($0)) kg" } ?? "–", "trend")
            }
            if let goal, let trendNow, let start {
                let total = abs(start - goal)
                let done = total > 0 ? min(1, max(0, (abs(start - trendNow)) / total)) : 1
                let left = trendNow - goal
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Goal \(FoodText.kg(goal)) kg")
                            .font(Typography.subtext)
                        Spacer()
                        Text(abs(left) < 0.3 ? "You're there" : "\(FoodText.kg(abs(left))) kg to go, by trend")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(FitnessStyle.weight.opacity(0.16))
                            Capsule().fill(FitnessStyle.weight).frame(width: geo.size.width * done)
                        }
                    }
                    .frame(height: 8)
                }
                .accessibilityElement(children: .combine)
            } else if goal == nil {
                Button("Set a goal weight") { settings = true }
                    .font(Typography.caption)
                    .foregroundStyle(photoTheme == nil ? FitnessStyle.deep : FitnessStyle.light)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 26)
    }

    private func signed(_ value: Double) -> String {
        abs(value) < 0.05 ? "±0 kg" : "\(value > 0 ? "+" : "−")\(FoodText.kg(abs(value))) kg"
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func chart(_ summary: FitnessSummary) -> some View {
        let days = range == .month ? 31 : range == .quarter ? 92 : 366
        let since = Day.calendar.date(byAdding: .day, value: -days, to: .now) ?? .now
        let points = summary.weights.filter { $0.day >= since }
        let trend = summary.trend.filter { $0.day >= since }
        let all = points.map(\.kg) + trend.map(\.kg)
        let low = (all.min() ?? 50) - 1
        let high = (all.max() ?? 80) + 1
        return VStack(alignment: .leading, spacing: 12) {
            SubTabs(selection: $range, tabs: [SubTab(value: .month, title: "Month"), SubTab(value: .quarter, title: "3 months"), SubTab(value: .year, title: "Year")])
            Chart {
                ForEach(points, id: \.day) { point in
                    PointMark(x: .value("Day", point.day), y: .value("kg", point.kg))
                        .foregroundStyle(FitnessStyle.weight.opacity(0.45))
                        .symbolSize(30)
                }
                ForEach(trend, id: \.day) { point in
                    LineMark(x: .value("Day", point.day), y: .value("Trend", point.kg))
                        .foregroundStyle(FitnessStyle.weight)
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }
                if let goal = UserProfile.current.details.goalWeightKg, goal >= low, goal <= high {
                    RuleMark(y: .value("Goal", goal))
                        .foregroundStyle(Theme.good.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
            }
            .chartYScale(domain: low...high)
            .frame(height: 180)
            .accessibilityLabel("Weigh-ins and the trend line")
        }
        .padding(16)
        .adaptiveGlass(radius: 24)
    }

    private func bodySection(_ summary: FitnessSummary, person: UserProfile) -> some View {
        let latest = summary.latestWeight
        let bmi: Double? = latest.flatMap { entry in heightCm > 0 ? entry.kg / pow(Double(heightCm) / 100, 2) : nil }
        let waist = summary.weights.last(where: { $0.waistCm != nil })?.waistCm ?? person.details.waistCm.map(Double.init)
        let fat = summary.weights.last(where: { $0.bodyFat != nil })?.bodyFat
        return VStack(alignment: .leading, spacing: 10) {
            Eyebrow("Body", color: photoTheme?.tone ?? FitnessStyle.deep)
            VStack(spacing: 0) {
                bodyRow("BMI", bmi.map { "\($0.formatted(.number.precision(.fractionLength(1)))) · \(UserProfile.band(bmi: $0))" } ?? "Add your height in Profile",
                        note: "Asian-Indian cut-offs: healthy is 18.5 to 22.9")
                Divider().opacity(0.5)
                bodyRow("Waist", waist.map { "\(Int($0)) cm" } ?? "Not measured",
                        note: (person.details.sex == .female) ? "Heart risk rises from 80 cm" : "Heart risk rises from 90 cm")
                Divider().opacity(0.5)
                bodyRow("Body fat", fat.map { "\($0.formatted(.number.precision(.fractionLength(0...1))))%" } ?? "Not measured",
                        note: "From a smart scale or a weigh-in")
            }
            .padding(.horizontal, 16)
            .adaptiveGlass(radius: 24)
        }
    }

    private func bodyRow(_ title: String, _ value: String, note: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typography.subtext)
                Text(note)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
            Spacer()
            Text(value)
                .font(Typography.subtext)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    /// The weigh-ins as Fitness History's calendar (`FitnessMonthCard`'s look): this month's card in front, swipe for
    /// the months before (`PeekDeck`). A weighed day is filled in the weight blue with its kilos under it; tap it to
    /// see that day's weigh-ins under the cards (with Delete). Opens on the latest one.
    @ViewBuilder
    private var historyList: some View {
        if !weights.isEmpty {
            let months = WeighInCalendar.months(weights)
            VStack(alignment: .leading, spacing: 10) {
                Eyebrow("Weigh-ins", color: photoTheme?.tone ?? FitnessStyle.deep)
                Text("Swipe for earlier months · tap a day")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                PeekDeck(
                    items: months.map(FitnessMonth.init),
                    onOpen: { _ in },
                    label: { "\($0.start.formatted(.dateTime.month(.wide).year())). Swipe for other months." },
                    tint: { _ in FitnessStyle.weight }
                ) { month, _, _ in
                    WeightMonthCard(month: month.start, weights: weights, picked: shownDay) { day in
                        withAnimation(.snappy) { pickedDay = day }
                    }
                }
                .padding(.top, 8)
                dayDetail
                    .padding(.top, 6)
            }
        }
    }

    /// The day whose weigh-ins show under the calendar: the one tapped, or the latest weigh-in's.
    private var shownDay: Date? {
        pickedDay ?? weights.last.map { Day.calendar.startOfDay(for: $0.day) }
    }

    /// That day's weigh-ins, newest first, each with Delete.
    @ViewBuilder
    private var dayDetail: some View {
        let calendar = Day.calendar
        let entries = shownDay.map { day in weights.filter { calendar.isDate($0.day, inSameDayAs: day) }.reversed() } ?? []
        if let day = shownDay {
            VStack(alignment: .leading, spacing: 0) {
                Text(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .padding(.top, 14)
                    .padding(.bottom, entries.isEmpty ? 14 : 4)
                if entries.isEmpty {
                    Text("No weigh-in this day.")
                        .font(Typography.subtext)
                        .padding(.bottom, 14)
                }
                ForEach(Array(entries)) { entry in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(FoodText.kg(entry.kg)) kg")
                                .font(Typography.subtext)
                                .monospacedDigit()
                            Text([entry.day.formatted(.dateTime.hour().minute()),
                                  entry.bodyFat.map { "\(FoodText.kg($0))% body fat" },
                                  entry.waistCm.map { "waist \(Int($0.rounded())) cm" },
                                  entry.sourceRaw == "health" ? "From Apple Health" : nil].compactMap { $0 }.joined(separator: " · "))
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        }
                        Spacer()
                        Button {
                            withAnimation(.snappy) { FoodLog.delete(entry, in: context) }
                        } label: {
                            Image(systemName: "trash")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Delete this weigh-in")
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .adaptiveGlass(radius: 22, shadow: false)
        }
    }
}

/// The months the weigh-in calendar shows and the weeks in each, Monday first (as Fitness History's).
enum WeighInCalendar {
    static var calendar: Calendar {
        var c = Day.calendar
        c.firstWeekday = 2
        return c
    }

    /// This month back to the first weigh-in's (at least three, at most twelve), newest first.
    static func months(_ weights: [WeightEntry]) -> [Date] {
        let calendar = calendar
        let thisMonth = calendar.dateInterval(of: .month, for: .now)?.start ?? .now
        let earliest = weights.first.flatMap { calendar.dateInterval(of: .month, for: $0.day)?.start } ?? thisMonth
        let back = max(2, min(11, calendar.dateComponents([.month], from: earliest, to: thisMonth).month ?? 2))
        return (0...back).compactMap { calendar.date(byAdding: .month, value: -$0, to: thisMonth) }
    }

    /// The Mondays of the weeks that touch the month.
    static func weeks(in month: Date) -> [Date] {
        let calendar = calendar
        guard let interval = calendar.dateInterval(of: .month, for: month),
              var start = calendar.dateInterval(of: .weekOfYear, for: interval.start)?.start else { return [] }
        var starts: [Date] = []
        while start < interval.end {
            starts.append(start)
            start = calendar.date(byAdding: .day, value: 7, to: start) ?? interval.end
        }
        return starts
    }
}

/// A month of weigh-ins as Fitness History's calendar card: a row a week, each day its number in a circle, filled in
/// the weight blue when you weighed in (the day's last weight under it), the shown day solid, today ringed.
struct WeightMonthCard: View {
    @Environment(\.photoTheme) private var photoTheme
    let month: Date
    let weights: [WeightEntry]
    let picked: Date?
    let onPick: (Date) -> Void

    private static let letters = ["M", "T", "W", "T", "F", "S", "S"]

    var body: some View {
        let calendar = WeighInCalendar.calendar
        let today = calendar.startOfDay(for: .now)
        var byDay: [Date: Double] = [:]
        for entry in weights { byDay[calendar.startOfDay(for: entry.day)] = entry.kg }   // sorted by time: the day's last wins
        let inMonth = weights.filter { calendar.isDate($0.day, equalTo: month, toGranularity: .month) }
        let starts = WeighInCalendar.weeks(in: month)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(month.formatted(.dateTime.month(.wide).year()))
                    .font(Typography.subtext)
                Spacer()
                Text(inMonth.isEmpty ? "No weigh-ins"
                     : "\(inMonth.count) weigh-in\(inMonth.count == 1 ? "" : "s") · \(FoodText.kg(inMonth.map(\.kg).reduce(0, +) / Double(inMonth.count))) kg average")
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
            }
            ForEach(starts, id: \.self) { start in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { offset in
                        let day = calendar.date(byAdding: .day, value: offset, to: start) ?? start
                        dayCell(day, kg: byDay[day], inMonth: calendar.isDate(day, equalTo: month, toGranularity: .month),
                                today: today, picked: picked.map { calendar.isDate($0, inSameDayAs: day) } ?? false)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, 3)
            }
            // Always six rows tall, so the cards of the stack line up.
            ForEach(0..<max(0, 6 - starts.count), id: \.self) { _ in
                Color.clear.frame(height: 58).accessibilityHidden(true)
            }
        }
        .padding(16)
        .background {
            // As Fitness History's month card: opaque, so the cards behind don't show through.
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(photoTheme.map { $0.deep.mix(with: $0.cream, by: 0.1) } ?? Color(hex: 0xFAF9F7))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(photoTheme.map { $0.cream.opacity(0.16) } ?? .white, lineWidth: 1))
                .shadow(color: (photoTheme?.deep ?? Theme.ink).opacity(photoTheme == nil ? 0.08 : 0.3), radius: 16, y: 10)
        }
    }

    private func dayCell(_ day: Date, kg: Double?, inMonth: Bool, today: Date, picked: Bool) -> some View {
        let ink = photoTheme?.cream ?? Theme.ink
        return Button { onPick(day) } label: {
            VStack(spacing: 3) {
                ZStack {
                    Circle().fill(kg == nil ? Color.clear : FitnessStyle.weight.opacity(picked ? 1 : 0.32))
                    Circle().stroke(ink.opacity(inMonth ? 0.08 : 0.04), lineWidth: 3).opacity(kg == nil ? 1 : 0)
                    Text("\(Day.calendar.component(.day, from: day))")
                        .font(Typography.caption)
                        .foregroundStyle(picked && kg != nil ? .white : inMonth ? ink : (photoTheme?.soft ?? Theme.subtle).opacity(0.5))
                }
                .frame(width: 34, height: 34)
                .overlay {
                    if day == today { Circle().strokeBorder(ink, lineWidth: 1).padding(-3) }
                    else if picked && kg == nil { Circle().strokeBorder(FitnessStyle.weight, lineWidth: 1.5).padding(-3) }
                }
                Text(kg.map { FoodText.kg($0) } ?? " ")
                    .font(Typography.caption)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
            .frame(height: 52)
            .opacity(inMonth ? 1 : 0.55)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(day > today)
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityValue(kg.map { "\(FoodText.kg($0)) kilograms" } ?? "No weigh-in")
    }
}

/// Logging a weigh-in: Construct's ruler for the kilos, then body fat and waist if you have them.
struct WeightLogSheet: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let last: WeightSnap?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var kg: Double?
    @State private var bodyFat = ""
    @State private var waist = ""
    @State private var when = Date.now

    /// The weigh-in's time as minutes since midnight, for the sun orb: on the picked day, and never later than
    /// now (the orb springs back to now if it's dragged past it today).
    private var minuteOfDay: Binding<Int> {
        Binding(
            get: {
                let parts = Day.calendar.dateComponents([.hour, .minute], from: when)
                return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            },
            set: { value in
                let day = Day.calendar.startOfDay(for: when)
                let picked = day.addingTimeInterval(TimeInterval(value * 60))
                when = min(picked, .now)
            }
        )
    }

    /// 12 or 24 hours, as the phone is set.
    private static var clock: SunOrb.Clock {
        (DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "").contains("a") ? .twelve : .twentyFour
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Eyebrow("Weigh-in", color: photoTheme?.tone ?? FitnessStyle.deep)
                    .padding(.top, 28)
                Text(kg.map { "\(FoodText.kg($0)) kg" } ?? "Drag the ruler")
                    .font(Typography.cardTitle)
                    .padding(.top, 4)
                    .contentTransition(.numericText())
                ValueRuler(value: kg, range: 30...200, resting: last?.kg ?? UserProfile.current.weightKg ?? 70, scale: .kilos, unit: "kg", label: "Weight") { value in
                    kg = value
                }
                .padding(.vertical, 12)
                .adaptiveGlass(radius: 22, shadow: false)
                // The gap sits outside the glass (it was inside, so the glass touched the heading).
                .padding(.top, 16)

                // The day on the dot month (as Date of birth), the time on Construct's sun orb.
                DotDateField(title: "Day", selection: $when, range: Date.distantPast...Date.now, accent: FitnessStyle.deep)
                    .padding(.horizontal, 16)
                    .adaptiveGlass(radius: 18, shadow: false)
                    .padding(.top, 14)

                VStack(spacing: 14) {
                    HStack {
                        Text("Time")
                            .font(Typography.subtext)
                        Spacer(minLength: 8)
                        Text(when.formatted(date: .omitted, time: .shortened))
                            .font(Typography.subtext)
                            .foregroundStyle(photoTheme == nil ? FitnessStyle.deep : FitnessStyle.light)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    .frame(minHeight: 52)
                    SunOrb(minutes: minuteOfDay, clock: Self.clock, size: 220, speed: 0)
                        .padding(.top, 14)
                        .padding(.bottom, 30)
                }
                .padding(.horizontal, 16)
                .adaptiveGlass(radius: 18, shadow: false)
                .padding(.top, 10)

                HStack(spacing: 8) {
                    TextField("Body fat % (optional)", text: $bodyFat)
                        .keyboardType(.decimalPad)
                    TextField("Waist cm (optional)", text: $waist)
                        .keyboardType(.decimalPad)
                }
                .font(Typography.subtext)
                .padding(14)
                .adaptiveGlass(radius: 18, shadow: false)
                .padding(.top, 10)

                if let problem = FitnessLimits.problem(bodyFat: Double(bodyFat.replacingOccurrences(of: ",", with: ".")), waistCm: Double(waist.replacingOccurrences(of: ",", with: "."))) {
                    Text(problem)
                        .font(Typography.caption)
                        .foregroundStyle(Theme.Metric.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                }

                AsyncButton(label: "Save weigh-in", leadingSymbol: "checkmark", tone: (photoTheme?.cream ?? Theme.ink), stretches: true, instant: true, showsLine: false) {
                    guard let kg else { return }
                    let fat = Double(bodyFat.replacingOccurrences(of: ",", with: "."))
                    let cm = Double(waist.replacingOccurrences(of: ",", with: "."))
                    guard FitnessLimits.problem(bodyFat: fat, waistCm: cm) == nil else { return }
                    FoodLog.addWeight(kg: kg, bodyFat: fat, waistCm: cm, on: when, in: context)
                    Toasts.shared.info("Weigh-in saved", "\(FoodText.kg(kg)) kg")
                    dismiss()
                }
                .disabled(kg == nil || FitnessLimits.problem(bodyFat: Double(bodyFat.replacingOccurrences(of: ",", with: ".")), waistCm: Double(waist.replacingOccurrences(of: ",", with: "."))) != nil)
                .padding(.top, 20)
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .adaptiveGround()
    }
}
