import Charts
import SwiftData
import SwiftUI

// The four Daily Metrics tabs, read from `MetricsSample` (MetricsData): Apple Health once it's
// connected, the demo account's samples (labelled by MetricsSourceBanner) otherwise. See DESIGN.md › Daily Metrics.

// MARK: - Overview

/// Overview: today's three rings, one insight, then a card per tab with its
/// headline number and a small chart. Tapping a card opens that tab.
struct OverviewTab: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    var onOpen: (MetricsTab) -> Void = { _ in }

    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query private var medications: [Medication]
    @Query private var goals: [PersonalGoal]

    private let sleep = MetricsSample.sleep

    var body: some View {
        let days = HealthProfileEngine.days(count: 28, notes: notes, medications: medications)
        let score = HealthProfileEngine.score(from: days)
        let usual = Int((HealthProfileEngine.average(days.dropLast().map(\.sleepHours)) * 60).rounded())
        let delta = sleep.totalMinutes - usual
        let move = MetricsSample.ring(0)
        let exercise = MetricsSample.ring(1)
        let steps = MetricsSample.weekSteps.last ?? 0

        MetricsPage(title: "Overview") {
            VStack(alignment: .leading, spacing: 6) {
                Eyebrow(HomeView.dayLine(.now), color: (photoTheme?.tone ?? Sky.metrics.eyebrow))
                Text("Your day at a glance")
                    .font(Typography.heading)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.bottom, 6)

            // The day's rings, only those there's a reading for (7 Dec): sleep when a night was recorded,
            // Move and Exercise when a watch gave its rings.
            let hasNight = sleep.totalMinutes > 0
            let rings = MetricsSample.ringsFromWatch
            if MetricsSample.hasAnything, hasNight || rings {
                HStack(spacing: 18) {
                    StackedRings(rings: (hasNight ? [(progress: sleep.achieved, color: Theme.Metric.purple)] : [])
                        + (rings ? [(progress: move.progress, color: Theme.Metric.orange), (progress: exercise.progress, color: Theme.Metric.green)] : []), lineWidth: 12)
                    .frame(width: 124, height: 124)
                    VStack(spacing: 12) {
                        if hasNight {
                            LegendRow(color: Theme.Metric.purple, name: "Sleep", value: "\(Int((sleep.achieved * 100).rounded()))%", detail: formatDuration(minutes: sleep.totalMinutes))
                        }
                        if rings {
                            LegendRow(color: Theme.Metric.orange, name: "Move", value: "\(Int((move.progress * 100).rounded()))%", detail: "\(move.value) kcal")
                            LegendRow(color: Theme.Metric.green, name: "Exercise", value: "\(Int((exercise.progress * 100).rounded()))%", detail: "\(exercise.value) min")
                        }
                    }
                }
                .padding(16)
                .adaptiveGlass()
            } else if MetricsData.shared.isReal {
                // Connected, but Apple Health had nothing to give. Before it's connected the banner
                // at the top of the page already says so, and says how.
                MetricsEmpty(
                    tab: .overview,
                    title: "No numbers yet",
                    message: "Your sleep, steps and heart rate appear here once Apple Health has them. Everything below is from what you log in Veya Health."
                )
            }

            CycleMetricsCard()
            MenHeartCard()

            // The same five insight cards as the Health Profile, shorter.
            InsightCarousel(
                insights: HealthProfileEngine.cards(from: days, score: score, goalCount: goals.count),
                height: 230,
                margin: MetricsLayout.margin,
                showsCare: true
            )
            .padding(.vertical, 4)

            // A card per tab, for the tabs that have something in them.
            if MetricsSample.hasSleep {
                OverviewCard(
                    tab: .sleep,
                    value: formatDuration(minutes: sleep.totalMinutes),
                    note: (MetricsSample.sleepScore.map { "Score \($0.total) · " } ?? "")
                        + (abs(delta) >= 5 && usual > 0 ? "\(delta > 0 ? "↑" : "↓") \(formatDuration(minutes: abs(delta))) vs usual · " : "")
                        + "\(Int((sleep.achieved * 100).rounded()))% of goal",
                    onOpen: onOpen
                ) {
                    HypnogramBars(stages: MetricsSample.hypnogram, maxHeight: 40)
                }
            }

            if MetricsSample.hasActivity {
                OverviewCard(
                    tab: .activity,
                    value: "\(steps.formatted()) steps",
                    note: [MetricsSample.ringsFromWatch ? "Move \(Int((move.progress * 100).rounded()))%" : nil,
                           MetricsSample.workouts.isEmpty ? nil : "\(MetricsSample.workouts.count) workout\(MetricsSample.workouts.count == 1 ? "" : "s")",
                           MetricsSample.distanceKm > 0 ? "\(MetricsSample.distanceKm.formatted()) km" : nil].compactMap { $0 }.joined(separator: " · "),
                    onOpen: onOpen
                ) {
                    HourBars(values: MetricsSample.hourlySteps, color: Theme.Metric.orange)
                        .frame(height: 40)
                }
            }

            if MetricsSample.hasVitals {
                OverviewCard(
                    tab: .vitals,
                    value: MetricsSample.hasRestingHeartRate ? "\(MetricsSample.restingHeartRate) bpm resting" : "\(MetricsSample.vitalTrends.count) readings",
                    note: MetricsSample.vitalTrends.isEmpty ? "Heart rate through today"
                        : MetricsSample.vitalsOutOfRange == 0 ? "\(MetricsSample.vitalTrends.count) readings in their usual range"
                        : "\(MetricsSample.vitalsOutOfRange) outside the usual range",
                    onOpen: onOpen
                ) {
                    TrendLine(values: MetricsSample.heartToday, color: Theme.Metric.red)
                        .frame(height: 40)
                }
            }
        }
    }
}

/// Men-friendly: the latest blood pressure on a strip of the bands (healthy
/// under 120, raised to 139, high from 140) with the reading marked, and resting
/// heart rate against the usual range. See DESIGN.md › Men-friendly.
private struct MenHeartCard: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    @AppStorage(MensCache.versionKey) private var version = 0

    var body: some View {
        let _ = version
        if UserProfile.current.mensHealthEnabled {
            let summary = MensCache.summary
            let resting = HealthProfileEngine.days(count: 7, notes: [], medications: []).last.map { Int($0.restingHeartRate.rounded()) }
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "heart.fill")
                        .font(Typography.caption)
                        .foregroundStyle(photoTheme == nil ? MenStyle.accent : MenStyle.light)
                        .frame(width: 28, height: 28)
                        .background(MenStyle.accent.opacity(0.15), in: Circle())
                    Text("Your heart")
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    Spacer()
                }
                if let latest = summary.latest {
                    let band = MensSummary.band(latest.systolic, latest.diastolic)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(latest.systolic)/\(latest.diastolic) · \(band.title)")
                            .font(Typography.numeral(28))
                            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text("Blood pressure on \(latest.day.formatted(.dateTime.day().month(.abbreviated)))" + (summary.average.map { " · 14-day average \($0.systolic)/\($0.diastolic)" } ?? ""))
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    GeometryReader { geo in
                        let low = 90.0, high = 180.0
                        let x = { (value: Double) in CGFloat((min(max(value, low), high) - low) / (high - low)) * geo.size.width }
                        ZStack(alignment: .leading) {
                            HStack(spacing: 2) {
                                Capsule().fill(Theme.good.opacity(0.5)).frame(width: max(4, x(120) - 2))
                                Capsule().fill(Theme.Metric.orange.opacity(0.5)).frame(width: max(4, x(140) - x(120) - 2))
                                Capsule().fill(Theme.Metric.red.opacity(0.5))
                            }
                            Circle()
                                .fill(Color.white)
                                .overlay(Circle().stroke(band.color, lineWidth: 3))
                                .frame(width: 16, height: 16)
                                .offset(x: min(max(0, x(Double(latest.systolic)) - 8), geo.size.width - 16))
                        }
                        .frame(maxHeight: .infinity)
                    }
                    .frame(height: 16)
                    HStack(spacing: 14) {
                        key("Healthy", Theme.good)
                        key("Raised 120+", Theme.Metric.orange)
                        key("High 140+", Theme.Metric.red)
                    }
                } else {
                    Text("Log a blood pressure reading in Men's Health to see it here, next to your heart rate.")
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                }
                // No reading (nothing from Apple Health) says nothing, not "0 bpm: low" (5 Dec).
                if let resting, resting > 0 {
                    Text("Resting heart rate \(resting) bpm: \(resting < 60 ? "low, common in fit men" : resting <= 80 ? "in the usual range for men (60–80)" : "above the usual 60–80; worth watching")")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .adaptiveGlass(radius: 24)
            .accessibilityElement(children: .combine)
        }
    }

    private func key(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize()
        }
    }
}

/// Women-friendly: where she is in her cycle, as a strip of the four phases with
/// today marked, and what that phase does to sleep and heart rate, so the numbers
/// above read in context. See DESIGN.md › Women-friendly.
private struct CycleMetricsCard: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    var body: some View {
        let person = UserProfile.current
        let cycle = CycleCache.summary
        if person.womensHealthEnabled, person.stage?.tracksCycle ?? true, cycle.hasData, let day = cycle.cycleDay, let phase = cycle.phase {
            let length = max(cycle.averageCycle, day)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "circle.dashed")
                        .font(Typography.caption)
                        .foregroundStyle(phase.color)
                        .frame(width: 28, height: 28)
                        .background(phase.color.opacity(0.15), in: Circle())
                    Text("Your cycle")
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    Spacer()
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Day \(day) · \(phase.title)")
                        .font(Typography.numeral(28))
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(Self.effect(phase))
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                }
                GeometryReader { geo in
                    let unit = geo.size.width / CGFloat(length)
                    ZStack(alignment: .leading) {
                        HStack(spacing: 2) {
                            // Outside a natural cycle (hormonal contraception, PCOS, perimenopause) only the period is drawn.
                            let segments = cycle.outlook.showsPhases ? Self.segments(length: length, period: cycle.averagePeriod) : [(phase: CyclePhase.menstrual, days: min(cycle.averagePeriod, length))]
                            ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                                Capsule()
                                    .fill(segment.phase.color.opacity(segment.phase == phase ? 1 : 0.35))
                                    .frame(width: max(4, unit * CGFloat(segment.days) - 2))
                            }
                        }
                        Circle()
                            .fill(Color.white)
                            .overlay(Circle().stroke(phase.color, lineWidth: 3))
                            .frame(width: 16, height: 16)
                            .offset(x: min(max(0, unit * (CGFloat(day) - 0.5) - 8), geo.size.width - 16))
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 16)
                CyclePhaseLegend(current: phase, onlyPeriod: !cycle.outlook.showsPhases)
            }
            .padding(16)
            .adaptiveGlass(radius: 24)
            .accessibilityElement(children: .combine)
        }
    }

    /// The four phases across a cycle of `length` days.
    static func segments(length: Int, period: Int) -> [(phase: CyclePhase, days: Int)] {
        let ovulation = max(period + 2, length - 14)
        let menstrual = min(period, ovulation - 2)
        let follicular = max(1, ovulation - 2 - menstrual)
        let window = 3
        let luteal = max(1, length - menstrual - follicular - window)
        return [(.menstrual, menstrual), (.follicular, follicular), (.ovulation, window), (.luteal, luteal)]
    }

    static func effect(_ phase: CyclePhase) -> String {
        switch phase {
        case .menstrual: "Energy can dip and sleep can be lighter in the first days. Your resting heart rate is often at its lowest."
        case .follicular: "Energy usually climbs. Resting heart rate and temperature sit at their lowest: a good time for harder workouts."
        case .ovulation: "Temperature rises a little after ovulation, and resting heart rate can tick up by 1 to 3 bpm."
        case .luteal: "Resting heart rate and temperature run a little higher, and sleep can be lighter before your period. That's normal."
        }
    }
}

/// A tab's card on Overview: icon and name, the headline value, a note and a
/// small chart, opening the tab.
private struct OverviewCard<Graph: View>: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let tab: MetricsTab
    let value: String
    let note: String
    let onOpen: (MetricsTab) -> Void
    @ViewBuilder let chart: Graph

    var body: some View {
        Button { onOpen(tab) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: tab.icon)
                        .font(Typography.caption)
                        .foregroundStyle(tab.color)
                        .frame(width: 28, height: 28)
                        .background(tab.color.opacity(0.15), in: Circle())
                    Text(tab.title)
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(Typography.caption)
                        .fontWeight(.bold)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(value)
                        .font(Typography.numeral(28))
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(note)
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                }
                chart
            }
            .padding(16)
            .adaptiveGlass(radius: 24)
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(tab.title): \(value). \(note)")
        .accessibilityAddTraits(.isButton)
    }
}

/// Last night as bars, one per 15 minutes: taller and warmer for lighter sleep.
struct HypnogramBars: View {
    /// Stage per 15 minutes: 0 deep, 1 core, 2 REM, 3 awake.
    let stages: [Int]
    var maxHeight: CGFloat = 80

    static let colors = [Theme.Metric.green, Theme.Metric.yellow, Theme.Metric.purple, Theme.Metric.orange]

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            // Kept inside the four stages: the record is synced, so a stage from a newer
            // app version mustn't read off the end.
            ForEach(Array(stages.enumerated()), id: \.offset) { _, raw in
                let stage = min(max(raw, 0), Self.colors.count - 1)
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Self.colors[stage])
                    .frame(height: maxHeight * (0.3 + 0.7 * CGFloat(stage) / 3))
            }
        }
        .frame(height: maxHeight, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

/// A day of hourly values as thin bars; the current hour is full colour.
struct HourBars: View {
    let values: [Int]
    var color: Color

    var body: some View {
        let peak = Double(values.max() ?? 1)
        let now = Day.calendar.component(.hour, from: .now)
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(values.enumerated()), id: \.offset) { hour, value in
                    Capsule()
                        .fill(hour == now ? color : color.opacity(hour < now ? 0.45 : 0.15))
                        .frame(height: max(3, geo.size.height * CGFloat(Double(value) / max(peak, 1))))
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Sleep

/// Sleep: last night in one number, the stages, four quick facts, the week,
/// bedtimes and what was measured while asleep.
struct SleepTab: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    private let sleep = MetricsSample.sleep

    /// Hours slept a night, over the nights that were measured. Apple Health has gaps (no watch
    /// worn, a night not logged) and may have no sleep at all, so a week of none averages 0 rather
    /// than NaN, which `Int(_:)` would refuse to take.
    static func averageHours(_ nights: [SleepNight]) -> Double {
        let slept = nights.filter { $0.hours > 0 }
        return slept.isEmpty ? 0 : slept.map(\.hours).reduce(0, +) / Double(slept.count)
    }

    var body: some View {
        let nights = MetricsSample.nights
        let slept = nights.filter { $0.hours > 0 }
        let average = Self.averageHours(nights)
        let goalHours = Double(sleep.goalMinutes) / 60
        let recorded = sleep.totalMinutes > 0

        MetricsPage(title: "Sleep") {
            if !MetricsSample.hasSleep {
                MetricsEmpty(
                    tab: .sleep,
                    title: "No sleep yet",
                    message: "Once Apple Health has a night's sleep, you'll see last night's stages, your week and how it sits against your goal. With a watch, wear it to bed."
                )
            } else {
                MetricsHero(
                    eyebrow: recorded ? "Last night" : "Sleep",
                    value: recorded ? formatDuration(minutes: sleep.totalMinutes) : "–",
                    line: recorded
                        ? "\(MetricsSample.bedtime) – \(MetricsSample.wakeTime)\n\(Int((sleep.achieved * 100).rounded()))% of your \(formatDuration(minutes: sleep.goalMinutes)) goal"
                        : "No sleep recorded last night\nYour goal is \(formatDuration(minutes: sleep.goalMinutes))",
                    color: MetricsTab.sleep.color
                ) {
                    Image("MetricsSleep")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 140)
                }
                .padding(.bottom, 4)

                // The score first, straight under last night (7 Dec).
                if recorded, let score = MetricsSample.sleepScore {
                    SleepScoreCard(score: score)
                }

                if recorded {
                    CareTakeView(topic: .metricsTab(
                        id: "sleep",
                        title: "Last night \(formatDuration(minutes: sleep.totalMinutes)), \(Int((sleep.achieved * 100).rounded()))% of goal",
                        summary: "Slept \(formatDuration(minutes: sleep.totalMinutes)) last night against a \(formatDuration(minutes: sleep.goalMinutes)) goal; this week's average is \(formatDuration(minutes: Int((average * 60).rounded()))). Efficiency \(Int((sleep.efficiency * 100).rounded()))%"
                            + (slept.count >= 2 ? ", consistency \(Int((sleep.consistency * 100).rounded()))%" : "")
                            + ", woke \(MetricsSample.awakenings) times"
                            + (MetricsSample.fellAsleepIn > 0 ? ", fell asleep in \(MetricsSample.fellAsleepIn) min" : "")
                            + (MetricsSample.sleepScore.map { ". Sleep score \($0.total) of 100 (\($0.band))" } ?? "") + ".",
                        take: sleep.achieved >= 0.9
                            ? "Your sleep is close to your goal. Steady nights like this help energy, mood and blood sugar."
                            : "You're a bit short of your sleep goal. Short nights can show up as tiredness, headaches or a higher resting heart rate, so watch for that in your notes.",
                        questions: ["Is my sleep enough?", "Could my sleep be linked to my symptoms?", "How can I sleep better?", "Can my medicines affect my sleep?"]
                    ))

                    if !MetricsSample.stageShares.isEmpty {
                        stagesCard
                    }

                    // Only what was measured (7 Dec): consistency needs two nights, "fell asleep" needs a source
                    // that records getting into bed, "woke up" needs stages.
                    TileGrid {
                        MetricTile(label: "Efficiency", value: "\(Int((sleep.efficiency * 100).rounded()))%", note: "Time asleep in bed", symbol: "bed.double.fill", tint: Theme.Metric.purple) {
                            ProgressRing(progress: sleep.efficiency, lineWidth: 4, color: Theme.Metric.purple, track: Theme.Metric.purple.opacity(0.15))
                                .frame(width: 26, height: 26)
                        }
                        if slept.count >= 2 {
                            MetricTile(label: "Consistency", value: "\(Int((sleep.consistency * 100).rounded()))%", note: "Same times all week", symbol: "clock.fill", tint: Theme.Metric.blue) {
                                ProgressRing(progress: sleep.consistency, lineWidth: 4, color: Theme.Metric.blue, track: Theme.Metric.blue.opacity(0.15))
                                    .frame(width: 26, height: 26)
                            }
                        }
                        if MetricsSample.fellAsleepIn > 0 {
                            MetricTile(label: "Fell asleep", value: "\(MetricsSample.fellAsleepIn)", unit: "min", note: "Under 20 is ideal", symbol: "moon.fill", tint: Theme.Metric.green)
                        }
                        if let awake = MetricsSample.stageShares.first(where: { $0.name == "Awake" }) {
                            MetricTile(label: "Woke up", value: "\(MetricsSample.awakenings)", unit: "times", note: "\(awake.minutes) min awake", symbol: "sunrise.fill", tint: Theme.Metric.orange)
                        }
                    }
                }

                // Only once a night has been measured: an empty week is a chart of nothing.
                if !slept.isEmpty {
                    ChartCard(title: "This week", trailing: "Avg \(formatDuration(minutes: Int((average * 60).rounded())))") {
                        let labels = recentWeekdays(max(nights.count, 7))
                        Chart {
                            ForEach(nights) { night in
                                BarMark(x: .value("Night", labels[night.id]), y: .value("Hours", night.hours), width: .fixed(20))
                                    .foregroundStyle(night.id == nights.count - 1 ? Theme.Metric.purple : Theme.Metric.purple.opacity(0.35))
                                    .cornerRadius(6)
                            }
                            RuleMark(y: .value("Goal", goalHours))
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle).opacity(0.6))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                .annotation(position: .top, alignment: .leading) {
                                    Text("Goal \(formatDuration(minutes: sleep.goalMinutes))")
                                        .font(Typography.caption)
                                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                }
                        }
                        .chartYScale(domain: 0...10)
                        .chartYAxis(.hidden)
                        .chartXAxis {
                            AxisMarks { value in
                                AxisValueLabel {
                                    if let day = value.as(String.self) {
                                        Text(day).font(Typography.caption)
                                    }
                                }
                            }
                        }
                        .frame(height: 150)
                        .accessibilityLabel("Sleep each night this week, average \(formatDuration(minutes: Int((average * 60).rounded())))")
                    }

                    ChartCard(title: "Bedtime and wake-up", trailing: "\(Int((sleep.consistency * 100).rounded()))% consistent") {
                        SleepSchedule(nights: nights)
                    }
                }

                if !MetricsSample.overnight.isEmpty {
                    Text("While you slept")
                        .font(Typography.button)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .padding(.top, 8)
                        .accessibilityAddTraits(.isHeader)

                    TileGrid {
                        ForEach(MetricsSample.overnight) { vital in
                            MetricTile(label: vital.name, value: vital.value, unit: vital.unit, note: vital.normal, symbol: vital.symbol, tint: vital.color) {
                                MeasuredTrend(values: vital.week, color: vital.color)
                                    .frame(width: 34, height: 18)
                            }
                        }
                    }
                }
            }
        }
    }

    private var stagesCard: some View {
        let shares = MetricsSample.stageShares
        // At least 1, so a night that came through with no minutes in any stage divides safely.
        let total = max(Double(shares.map(\.minutes).reduce(0, +)), 1)
        return ChartCard(title: "Sleep stages", trailing: "\(MetricsSample.bedtime) – \(MetricsSample.wakeTime)") {
            HypnogramBars(stages: MetricsSample.hypnogram, maxHeight: 80)

            // Each stage's share as one bar.
            GeometryReader { geo in
                HStack(spacing: 3) {
                    ForEach(shares) { share in
                        Capsule()
                            .fill(share.color)
                            .frame(width: max(4, (geo.size.width - 9) * CGFloat(Double(share.minutes) / total)))
                    }
                }
            }
            .frame(height: 8)
            .padding(.top, 4)
            .accessibilityHidden(true)

            VStack(spacing: 8) {
                ForEach(shares) { share in
                    LegendRow(
                        color: share.color,
                        name: share.name,
                        value: formatDuration(minutes: share.minutes),
                        detail: "\(Int((Double(share.minutes) / total * 100).rounded()))%"
                    )
                }
            }
            .padding(.top, 2)
        }
    }
}

/// Each night from lights out to waking, on a 9 PM to 9 AM line.
private struct SleepSchedule: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let nights: [SleepNight]

    private let start = 21.0
    private let end = 33.0

    var body: some View {
        let labels = recentWeekdays(max(nights.count, 7))
        // A night's place in the list is its weekday; nights with nothing recorded have no bar to draw.
        VStack(spacing: 8) {
            ForEach(nights.filter { $0.hours > 0 }) { night in
                HStack(spacing: 10) {
                    Text(labels[night.id])
                        .font(Typography.caption)
                        .foregroundStyle(night.id == nights.count - 1 ? (photoTheme?.cream ?? Theme.ink) : (photoTheme?.soft ?? Theme.subtle))
                        .frame(width: 30, alignment: .leading)
                    GeometryReader { geo in
                        let x0 = geo.size.width * CGFloat((night.bedtime - start) / (end - start))
                        let x1 = geo.size.width * CGFloat((night.wake - start) / (end - start))
                        ZStack(alignment: .leading) {
                            Capsule().fill(photoTheme.map { $0.cream.opacity(0.14) } ?? Theme.solid.opacity(0.6))
                            Capsule()
                                .fill(LinearGradient(colors: [Theme.Metric.purple, Theme.Metric.blue], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(8, x1 - x0))
                                .offset(x: x0)
                                .opacity(night.id == nights.count - 1 ? 1 : 0.55)
                        }
                    }
                    .frame(height: 10)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(labels[night.id]): \(sleepClock(night.bedtime)) to \(sleepClock(night.wake))")
            }
            HStack(spacing: 10) {
                Color.clear.frame(width: 30, height: 1)
                HStack {
                    ForEach(["9 PM", "12 AM", "3 AM", "6 AM", "9 AM"], id: \.self) { label in
                        Text(label)
                        if label != "9 AM" { Spacer(minLength: 0) }
                    }
                }
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
            .accessibilityHidden(true)
        }
    }
}

// MARK: - Activity

/// Activity: today's steps, the three rings, steps through the day, the week
/// against the goal, and today's workouts.
struct ActivityTab: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    var body: some View {
        let steps = MetricsSample.weekSteps.last ?? 0
        let goal = Int(HealthProfileEngine.stepGoal)
        let counted = MetricsSample.weekSteps.filter { $0 > 0 }
        let average = counted.reduce(0, +) / max(counted.count, 1)
        let hourly = MetricsSample.hourlySteps
        let busiest = hourly.indices.max { hourly[$0] < hourly[$1] }

        MetricsPage(title: "Activity") {
            if !MetricsSample.hasActivity {
                MetricsEmpty(
                    tab: .activity,
                    title: "No activity yet",
                    message: "Once Apple Health has your steps, your rings or a workout, you'll see today by the hour and your week here."
                )
            } else {
                MetricsHero(
                    eyebrow: "Today",
                    value: steps.formatted(),
                    unit: "steps",
                    line: [MetricsSample.distanceKm > 0 ? "\(MetricsSample.distanceKm.formatted()) km" : nil,
                           MetricsSample.flightsClimbed > 0 ? "\(MetricsSample.flightsClimbed) floors climbed" : nil]
                        .compactMap { $0 }.joined(separator: " · "),
                    color: MetricsTab.activity.color
                ) {
                    LottieArt("Cycling")
                        .frame(height: 150)
                }
                .padding(.bottom, 4)

                CareTakeView(topic: .metricsTab(
                    id: "activity",
                    title: "\(steps.formatted()) steps today",
                    summary: "\(steps.formatted()) steps today against a \(goal.formatted()) goal; this week's average is \(average.formatted()) a day."
                        + (MetricsSample.distanceKm > 0 ? " \(MetricsSample.distanceKm.formatted()) km today." : "")
                        + (MetricsSample.flightsClimbed > 0 ? " \(MetricsSample.flightsClimbed) floors today." : "")
                        + MetricsSample.activityMore.map { " \($0.name): \($0.value) \($0.unit)." }.joined(),
                    take: steps >= goal
                        ? "You've hit your step goal. Regular movement like this helps blood sugar, cholesterol and sleep."
                        : "You're under your step goal today. A short walk after meals is an easy way to add steps, and it helps blood sugar and sleep.",
                    questions: ["Am I active enough?", "Does activity help my cholesterol or sugar?", "How can I move more safely?", "Is my activity linked to my symptoms?"]
                ))

                // The rings only with a watch's own summary: without one, there are no real goals to close.
                if MetricsSample.ringsFromWatch {
                    HStack(spacing: 18) {
                        StackedRings(rings: MetricsSample.activityRings.map { (progress: $0.progress, color: $0.color) }, lineWidth: 12)
                            .frame(width: 124, height: 124)
                        VStack(spacing: 12) {
                            ForEach(MetricsSample.activityRings) { ring in
                                LegendRow(color: ring.color, name: ring.name, value: "\(ring.value)/\(ring.goal)", detail: ring.unit)
                            }
                        }
                    }
                    .padding(16)
                    .adaptiveGlass()
                }

                if let busiest, hourly[busiest] > 0 {
                ChartCard(title: "Steps by hour", trailing: "Busiest \(hourLabel(busiest))–\(hourLabel(busiest + 1))") {
                    HourBars(values: MetricsSample.hourlySteps, color: Theme.Metric.orange)
                        .frame(height: 90)
                    HStack {
                        ForEach(["12 AM", "6 AM", "12 PM", "6 PM", "11 PM"], id: \.self) { label in
                            Text(label)
                            if label != "11 PM" { Spacer(minLength: 0) }
                        }
                    }
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
                }

                if !counted.isEmpty {
                ChartCard(title: "This week", trailing: "Avg \(average.formatted())") {
                    let labels = recentWeekdays()
                    Chart {
                        ForEach(Array(MetricsSample.weekSteps.enumerated()), id: \.offset) { index, value in
                            BarMark(x: .value("Day", labels[index]), y: .value("Steps", value), width: .fixed(20))
                                .foregroundStyle(value >= goal ? Theme.Metric.orange : Theme.Metric.orange.opacity(0.35))
                                .cornerRadius(6)
                        }
                        RuleMark(y: .value("Goal", goal))
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle).opacity(0.6))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .annotation(position: .top, alignment: .leading) {
                                Text("Goal \(goal.formatted())")
                                    .font(Typography.caption)
                                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            }
                    }
                    .chartYAxis(.hidden)
                    .chartXAxis {
                        AxisMarks { value in
                            AxisValueLabel {
                                if let day = value.as(String.self) {
                                    Text(day).font(Typography.caption)
                                }
                            }
                        }
                    }
                    .frame(height: 150)
                    .accessibilityLabel("Steps each day this week, average \(average.formatted())")
                }
                }

                // Today's other numbers, each only when Apple Health has it (7 Dec).
                if MetricsSample.distanceKm > 0 || MetricsSample.flightsClimbed > 0 || !MetricsSample.activityMore.isEmpty {
                    TileGrid {
                        if MetricsSample.distanceKm > 0 {
                            MetricTile(label: "Distance", value: MetricsSample.distanceKm.formatted(), unit: "km", note: "Walking and running", symbol: "figure.walk", tint: Theme.Metric.blue)
                        }
                        if MetricsSample.flightsClimbed > 0 {
                            MetricTile(label: "Floors", value: "\(MetricsSample.flightsClimbed)", note: "Flights climbed", symbol: "figure.stairs", tint: Theme.Metric.purple)
                        }
                        ForEach(MetricsSample.activityMore) { item in
                            MetricTile(label: item.name, value: item.value, unit: item.unit, note: item.normal, symbol: item.symbol, tint: item.color)
                        }
                    }
                }

                if !MetricsSample.workouts.isEmpty {
                    ChartCard(title: "Workouts", trailing: "\(MetricsSample.workouts.count) today") {
                        VStack(spacing: 12) {
                            ForEach(MetricsSample.workouts) { workout in
                                HStack(spacing: 12) {
                                    Image(systemName: workout.symbol)
                                        .font(Typography.subtext)
                                        .foregroundStyle(workout.color)
                                        .frame(width: 40, height: 40)
                                        .background(workout.color.opacity(0.15), in: Circle())
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(workout.name)
                                            .font(Typography.subtext)
                                            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                                        Text(workout.detail)
                                            .font(Typography.caption)
                                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                    }
                                    Spacer(minLength: 0)
                                    Text(workout.time)
                                        .font(Typography.caption)
                                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                }

                if !MetricsSample.mobility.isEmpty {
                    VitalList(title: "Mobility", trailing: "From walking with your iPhone", vitals: MetricsSample.mobility)
                }
            }
        }
    }

    /// "5 PM" for an hour of the day (24 reads as midnight).
    private func hourLabel(_ hour: Int) -> String {
        let h = hour % 24
        return h == 0 ? "12 AM" : h < 12 ? "\(h) AM" : h == 12 ? "12 PM" : "\(h - 12) PM"
    }
}

// MARK: - Vitals

/// Vitals: resting heart rate up top, heart rate through today, each vital
/// with its week and whether it's in range, then the half-year trend.
struct VitalsTab: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    var body: some View {
        let today = MetricsSample.heartToday
        let peak = today.enumerated().max { $0.element < $1.element }
        let measured = today.filter { $0 > 0 }
        let outside = MetricsSample.vitalsOutOfRange

        MetricsPage(title: "Vitals") {
            if !MetricsSample.hasVitals {
                MetricsEmpty(
                    tab: .vitals,
                    title: "No vitals yet",
                    message: "Once Apple Health has your heart rate, you'll see today's range, each vital against its normal range and the half-year trend here."
                )
            } else {
                // The hero is resting heart rate when Apple Health has it, else today's average heart rate,
                // else the first vital it does have (7 Dec: never a reading that isn't there).
                let first = MetricsSample.vitalTrends.first
                MetricsHero(
                    eyebrow: MetricsSample.hasRestingHeartRate ? "Resting heart rate" : !measured.isEmpty ? "Heart rate today" : (first?.name ?? "Vitals"),
                    value: MetricsSample.hasRestingHeartRate ? MetricsSample.restingHeartRate
                        : !measured.isEmpty ? "\(Int((measured.reduce(0, +) / Double(measured.count)).rounded()))" : (first?.value ?? "–"),
                    unit: MetricsSample.hasRestingHeartRate || !measured.isEmpty ? "bpm" : (first?.unit ?? ""),
                    line: MetricsSample.vitalTrends.isEmpty ? "From Apple Health"
                        : outside == 0 ? "Your readings are in\ntheir usual range" : "\(outside) reading\(outside == 1 ? "" : "s") outside\nthe usual range",
                    color: MetricsTab.vitals.color
                ) {
                    LottieArt("Vitals")
                        .frame(height: 170)
                }
                .padding(.bottom, 4)

                if MetricsSample.hasRestingHeartRate {
                CareTakeView(topic: .metricsTab(
                    id: "vitals",
                    title: "Resting heart rate \(MetricsSample.restingHeartRate) bpm",
                    summary: "Resting heart rate \(MetricsSample.restingHeartRate) bpm, in the normal range all week. Today's heart rate ranged \(Int(today.min() ?? 0))–\(Int(today.max() ?? 0)) bpm.",
                    take: "A steady resting heart rate is a good sign. A rise of 5 bpm or more for several days is worth noting, especially after starting a new medicine.",
                    questions: ["Is my heart rate normal?", "Can my medicines affect my heart rate?", "What change would be worrying?", "Is it linked to my sleep?"]
                ))
                }

                if !measured.isEmpty {
                ChartCard(title: "Heart rate today", trailing: "Range \(Int(today.min() ?? 0))–\(Int(today.max() ?? 0)) bpm") {
                    Chart {
                        ForEach(Array(today.enumerated()), id: \.offset) { hour, bpm in
                            AreaMark(x: .value("Hour", hour), yStart: .value("Base", 40), yEnd: .value("BPM", bpm))
                                .foregroundStyle(LinearGradient(colors: [Theme.Metric.red.opacity(0.25), Theme.Metric.red.opacity(0)], startPoint: .top, endPoint: .bottom))
                                .interpolationMethod(.catmullRom)
                            LineMark(x: .value("Hour", hour), y: .value("BPM", bpm))
                                .foregroundStyle(Theme.Metric.red)
                                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                .interpolationMethod(.catmullRom)
                        }
                        if let peak {
                            PointMark(x: .value("Hour", peak.offset), y: .value("BPM", peak.element))
                                .symbol {
                                    Circle().fill(.white).frame(width: 12, height: 12)
                                        .overlay(Circle().stroke(Theme.Metric.red, lineWidth: 3))
                                }
                                // Kept inside the plot so it never runs into the card's title.
                                .annotation(position: .top, spacing: 6, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                                    Text("\(Int(peak.element)) bpm · \(sleepClock(Double(peak.offset)))")
                                        .font(Typography.caption)
                                        .foregroundStyle((photoTheme?.deep ?? .white))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background((photoTheme?.cream ?? Theme.ink), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        .fixedSize()
                                }
                        }
                    }
                    .chartXScale(domain: 0...23)
                    .chartYScale(domain: 40...150)
                    .chartYAxis(.hidden)
                    .chartXAxis {
                        AxisMarks(values: [0, 6, 12, 18, 23]) { value in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [1, 5]))
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle).opacity(0.5))
                            AxisValueLabel {
                                if let hour = value.as(Int.self) {
                                    Text(hour == 23 ? "Now" : sleepClock(Double(hour)).replacingOccurrences(of: ":00", with: ""))
                                        .font(Typography.caption)
                                }
                            }
                        }
                    }
                    .frame(height: 180)
                    .padding(.top, 6)
                    .accessibilityLabel("Heart rate today, from \(Int(today.min() ?? 0)) to \(Int(today.max() ?? 0)) beats per minute")
                }
                }

                if !MetricsSample.heartAlerts.isEmpty {
                    HeartAlertsCard(alerts: MetricsSample.heartAlerts)
                }

                if !MetricsSample.vitalTrends.isEmpty {
                    ChartCard(title: "Your vitals", trailing: "Last 7 days") {
                        VStack(spacing: 0) {
                            ForEach(Array(MetricsSample.vitalTrends.enumerated()), id: \.offset) { index, vital in
                                if index > 0 { Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06)) }
                                VitalRow(vital: vital)
                                    .padding(.vertical, 10)
                            }
                        }
                    }
                }

                if !MetricsSample.mindHearing.isEmpty {
                    VitalList(title: "Mind, hearing and water", trailing: "Last 7 days", vitals: MetricsSample.mindHearing)
                }

                if MetricsSample.heartRate.contains(where: { $0.resting > 0 || $0.active > 0 }) {
                    ChartCard(title: "Resting vs active, this year", trailing: "Active · Resting") {
                        HeartRateChart(
                            points: MetricsSample.heartRate,
                            months: MetricsSample.heartRateMonths,
                            highlight: MetricsSample.heartRateHighlight
                        )
                        .frame(height: 130)
                    }
                }
            }
        }
    }
}

/// One vital: tinted icon, name, value and normal range, its week and status.
private struct VitalRow: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let vital: VitalTrend

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: vital.symbol)
                .font(Typography.subtext)
                .foregroundStyle(vital.color)
                .frame(width: 36, height: 36)
                .background(vital.color.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(vital.name)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(vital.value)
                        .font(Typography.numeral(22))
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    Text(vital.unit)
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
                Text(vital.normal)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 8) {
                if !vital.status.isEmpty {
                    StatusChip(text: vital.status, color: vital.status == "Normal" || vital.status == "OK" ? Theme.good : Theme.Metric.orange)
                }
                MeasuredTrend(values: vital.week, color: vital.color)
                    .frame(width: 64, height: 24)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(vital.name) \(vital.value) \(vital.unit)\(vital.status.isEmpty ? "" : ", \(vital.status)"). \(vital.normal)")
    }
}

// MARK: - Shared pieces

/// A trend from the days that were measured only (a day without a reading isn't a zero); nothing under two.
struct MeasuredTrend: View {
    let values: [Double]
    var color: Color = Theme.ink

    var body: some View {
        let measured = values.filter { $0 > 0 }
        if measured.count >= 2 {
            TrendLine(values: measured, color: color)
        }
    }
}

/// A glass card of vitals as rows (Mobility; Mind, hearing and water).
struct VitalList: View {
    @Environment(\.photoTheme) private var photoTheme
    let title: String
    var trailing: String? = nil
    let vitals: [VitalTrend]

    var body: some View {
        ChartCard(title: title, trailing: trailing) {
            VStack(spacing: 0) {
                ForEach(Array(vitals.enumerated()), id: \.offset) { index, vital in
                    if index > 0 { Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06)) }
                    VitalRow(vital: vital)
                        .padding(.vertical, 10)
                }
            }
        }
    }
}

/// The watch's heart alerts in the last 30 days, only those that happened.
private struct HeartAlertsCard: View {
    @Environment(\.photoTheme) private var photoTheme
    let alerts: [HeartAlert]

    var body: some View {
        ChartCard(title: "Alerts", trailing: "Last 30 days") {
            VStack(spacing: 12) {
                ForEach(alerts) { alert in
                    HStack(spacing: 12) {
                        Image(systemName: alert.symbol)
                            .font(Typography.subtext)
                            .foregroundStyle(alert.color)
                            .frame(width: 36, height: 36)
                            .background(alert.color.opacity(0.15), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(alert.name)
                                .font(Typography.subtext)
                                .foregroundStyle(photoTheme?.cream ?? Theme.ink)
                            Text(alert.detail)
                                .font(Typography.caption)
                                .foregroundStyle(photoTheme?.soft ?? Theme.subtle)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        Text("\(alert.count)×")
                            .font(Typography.numeral(22))
                            .foregroundStyle(photoTheme?.cream ?? Theme.ink)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Last night's sleep score: a ring drawing to the score in the band's colour, the three parts as bars against
/// their share (duration 50, bedtime 30, interruptions 20), and the week's scores as small bars.
private struct SleepScoreCard: View {
    @Environment(\.photoTheme) private var photoTheme
    let score: SleepScoreSummary

    var body: some View {
        ChartCard(title: "Sleep score", trailing: score.band) {
            HStack(spacing: 18) {
                ZStack {
                    ProgressRing(progress: Double(score.total) / 100, lineWidth: 10, color: score.color, track: score.color.opacity(0.15))
                    VStack(spacing: 0) {
                        Text("\(score.total)")
                            .font(Typography.numeral(40))
                            .foregroundStyle(photoTheme?.cream ?? Theme.ink)
                            .contentTransition(.numericText())
                        Text("of 100")
                            .font(Typography.caption)
                            .foregroundStyle(photoTheme?.soft ?? Theme.subtle)
                    }
                }
                .frame(width: 112, height: 112)
                VStack(spacing: 12) {
                    part("Duration", score.duration, of: 50, color: Theme.Metric.purple)
                    part("Bedtime", score.bedtime, of: 30, color: Theme.Metric.blue)
                    part("Interruptions", score.interruptions, of: 20, color: Theme.Metric.orange)
                }
            }
            if score.week.compactMap({ $0 }).count >= 2 {
                week
                    .padding(.top, 6)
            }
            Text("Apple's own score isn't shared with apps. This one is worked out from the same three parts, so it lands close.")
                .font(Typography.caption)
                .foregroundStyle(photoTheme?.soft ?? Theme.subtle)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Sleep score \(score.total) of 100, \(score.band). Duration \(score.duration) of 50, bedtime \(score.bedtime) of 30, interruptions \(score.interruptions) of 20.")
    }

    private func part(_ name: String, _ value: Int, of total: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(name)
                    .foregroundStyle(photoTheme?.soft ?? Theme.subtle)
                Spacer()
                Text("\(value)/\(total)")
                    .foregroundStyle(photoTheme?.cream ?? Theme.ink)
                    .monospacedDigit()
            }
            .font(Typography.caption)
            GeometryReader { geo in
                Capsule().fill(color.opacity(0.15))
                    .overlay(alignment: .leading) {
                        Capsule().fill(color).frame(width: geo.size.width * CGFloat(value) / CGFloat(max(total, 1)))
                    }
            }
            .frame(height: 6)
        }
    }

    /// The week's scores as bars, a night without one as a faint dot.
    private var week: some View {
        let labels = recentWeekdays(7)
        let days = Array(score.week.suffix(7))
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(days.enumerated()), id: \.offset) { index, value in
                VStack(spacing: 4) {
                    if let value {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(index == days.count - 1 ? score.color : score.color.opacity(0.35))
                            .frame(height: max(4, 40 * CGFloat(value) / 100))
                    } else {
                        Circle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.15)).frame(width: 4, height: 4)
                    }
                    Text(labels.indices.contains(index + labels.count - days.count) ? labels[index + labels.count - days.count] : "")
                        .font(Typography.caption)
                        .foregroundStyle(photoTheme?.soft ?? Theme.subtle)
                }
                .frame(maxWidth: .infinity, alignment: .bottom)
            }
        }
        .frame(height: 62, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

/// A tab with nothing in it yet: what will show here once Apple Health has it. The banner above
/// says how to connect and carries the button, so this stays a quiet note rather than a second one.
struct MetricsEmpty: View {
    let tab: MetricsTab
    let title: String
    let message: String

    var body: some View {
        InlineEmptyState(symbol: tab.symbol, title: title, message: message, tint: tab.color)
    }
}

enum MetricsLayout {
    /// Side margin for Daily Metrics screens (342pt content on a 390pt screen).
    static let margin: CGFloat = 24
}

/// A tab's scrolling page: its sections 12pt apart. The navbar names it, so
/// there's no title.
struct MetricsPage<Content: View>: View {

    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                MetricsSourceBanner()
                content
            }
            .padding(.horizontal, MetricsLayout.margin)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
    }
}

/// Glass card with a small title (and an optional note on the right), holding a chart.
struct ChartCard<Content: View>: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let title: String
    var trailing: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .foregroundStyle((photoTheme?.cream ?? (photoTheme?.cream ?? Theme.ink)))
                Spacer()
                if let trailing {
                    Text(trailing)
                        .foregroundStyle((photoTheme?.soft ?? (photoTheme?.soft ?? Theme.subtle)))
                }
            }
            .font(Typography.caption)
            content
        }
        .padding(16)
        .adaptiveGlass(radius: 24)
    }
}
