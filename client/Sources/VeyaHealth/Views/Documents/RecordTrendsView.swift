import Charts
import SwiftUI

// The top of the Trends tab: how results and medicines actually changed, each
// with Care+'s take and a way into the chat. The upload counts follow below.
// See DESIGN.md › Documents › Trends.

// MARK: - Lab Reports

/// The summary, then subtabs: Changes (tests in 2+ reports, worse first), First
/// results (tests with one result so far) and Uploads (the upload counts).
struct LabTrendsSection<Uploads: View>: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    enum Tab: Hashable { case changes, first, uploads }

    let documents: [MedicalDocument]
    @ViewBuilder let uploads: Uploads

    @State private var tab: Tab? = nil

    var body: some View {
        let summary = RecordTrends.labs(in: documents)
        let current = tab ?? (summary.trends.isEmpty ? (summary.singles.isEmpty ? .uploads : .first) : .changes)

        VStack(alignment: .leading, spacing: 12) {
            if !summary.trends.isEmpty || !summary.singles.isEmpty {
                TrendSummary(items: [
                    .init(value: summary.improved, label: "Improved", color: Theme.good, symbol: "checkmark.circle.fill"),
                    .init(value: summary.worse, label: "Worse", color: Theme.Metric.orange, symbol: "exclamationmark.triangle.fill"),
                    .init(value: summary.outOfRange, label: "Out of range", color: Theme.Metric.red, symbol: "scope"),
                ])
            }

            SubTabs(
                selection: Binding(get: { current }, set: { tab = $0 }),
                tabs: [
                    SubTab(value: .changes, title: "Changes", count: summary.trends.count),
                    SubTab(value: .first, title: "First results", count: summary.singles.count),
                    SubTab(value: .uploads, title: "Uploads"),
                ]
            )
            .padding(.top, 4)

            Group {
                switch current {
                case .changes:
                    if summary.trends.isEmpty {
                        TrendsNote(text: "Changes show up once the same test is in two of your reports.")
                    } else {
                        ForEach(summary.trends) { trend in
                            TestTrendCard(trend: trend)
                        }
                    }
                case .first:
                    if summary.singles.isEmpty {
                        TrendsNote(text: "Every test you've had has been done more than once. See Changes.")
                    } else {
                        Text("Tested once so far. Test again to see a trend.")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .fixedSize(horizontal: false, vertical: true)
                        VStack(spacing: 0) {
                            ForEach(Array(summary.singles.enumerated()), id: \.element.id) { index, trend in
                                if index > 0 { Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06)) }
                                SingleResultRow(trend: trend)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 4)
                        .adaptiveGlass(radius: 24, shadow: false)
                    }
                case .uploads:
                    uploads
                }
            }
            .id(current)
            .transition(.opacity)
        }
        .animation(.snappy, value: current)
    }
}

private struct TrendsNote: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let text: String

    var body: some View {
        Label(text, systemImage: "chart.line.uptrend.xyaxis")
            .font(Typography.subtext)
            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            .fixedSize(horizontal: false, vertical: true)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .adaptiveGlass(radius: 22, shadow: false)
    }
}

/// Three counts split by hairlines.
private struct TrendSummary: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    struct Item: Identifiable {
        let value: Int
        let label: String
        let color: Color
        let symbol: String
        var id: String { label }
    }

    let items: [Item]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Rectangle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.08)).frame(width: 1, height: 44)
                }
                VStack(spacing: 4) {
                    HStack(spacing: 4) {
                        Image(systemName: item.symbol)
                            .font(Typography.caption)
                            .fontWeight(.bold)
                        Text("\(item.value)")
                            .font(Typography.numeral(28))
                    }
                    .foregroundStyle(item.value == 0 ? (photoTheme?.soft ?? Theme.subtle) : item.color)
                    Text(item.label)
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 16)
        .adaptiveGlass(radius: 24)
    }
}

private func number(_ value: Double) -> String {
    value.rounded() == value ? value.formatted(.number.precision(.fractionLength(0))) : value.formatted(.number.precision(.fractionLength(1)))
}

private func shortDay(_ date: Date) -> String {
    date.formatted(.dateTime.day().month(.abbreviated))
}

/// Improved / Worse / Steady, judged against the range.
private struct DirectionTag: View {
    let direction: RecordTrends.TestTrend.Direction

    var body: some View {
        let (title, symbol, color): (String, String, Color) = switch direction {
        case .improved: ("Improved", "checkmark.circle.fill", Theme.good)
        case .worse: ("Worse", "exclamationmark.triangle.fill", Theme.Metric.orange)
        case .steady: ("Steady", "equal.circle.fill", Theme.Metric.purple)
        }
        Label(title, systemImage: symbol)
            .font(Typography.caption)
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(color.opacity(0.12), in: Capsule())
            .fixedSize()
    }
}

/// One test across reports: the change since the last report in big numbers,
/// every result on a line with the normal range shaded, and Care+'s take.
private struct TestTrendCard: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let trend: RecordTrends.TestTrend

    var body: some View {
        let latest = trend.latest
        let out = latest.flag != .normal
        let tint: Color = trend.direction == .worse ? Theme.Metric.orange : (trend.direction == .improved ? Theme.good : (photoTheme?.cream ?? Theme.ink))
        let previous = trend.previous

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: trend.category.symbol)
                    .font(Typography.caption)
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(trend.category.color, in: Circle())
                Text(trend.test)
                    .font(Typography.button)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                DirectionTag(direction: trend.direction)
            }

            if let previous {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(number(previous.value))
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        Image(systemName: "arrow.right")
                            .font(Typography.subtext)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        Text(number(trend.last.value))
                            .foregroundStyle(tint)
                        Text(trend.unit)
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                    .font(Typography.numeral(40))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    let change = trend.change
                    Text("\(change >= 0 ? "Up" : "Down") \(number(abs(change))) (\(Int((abs(trend.percent) * 100).rounded()))%) since \(shortDay(previous.date)) · " + (out ? "still \(latest.flag == .high ? "above" : "below") \(latest.range)" : "in range \(latest.range)"))
                        .font(Typography.caption)
                        .foregroundStyle(out ? Theme.Metric.orange : Theme.good)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(Array(SexLabs.notes(latest).enumerated()), id: \.offset) { _, note in
                        Text(note.text)
                            .font(Typography.caption)
                            .foregroundStyle(note.color)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }

            TestHistoryChart(trend: trend)
                .frame(height: 130)

            CareTakeView(topic: .labTrend(trend))
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 26, shadow: false)
    }
}

/// Every result for a test, with the normal range shaded green and each point labelled.
private struct TestHistoryChart: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let trend: RecordTrends.TestTrend

    private var yDomain: ClosedRange<Double> {
        let values = trend.points.map(\.value) + [trend.low, trend.high].compactMap { $0 }
        let low = values.min() ?? 0, high = values.max() ?? 1
        let pad = max((high - low) * 0.25, abs(high) * 0.05, 0.1)
        return (low - pad)...(high + pad)
    }

    private var xDomain: ClosedRange<Date> {
        let first = trend.points.first?.date ?? .now, last = trend.last.date
        let span = max(last.timeIntervalSince(first), 86_400 * 7)
        return first.addingTimeInterval(-span * 0.12)...last.addingTimeInterval(span * 0.12)
    }

    var body: some View {
        let y = yDomain, x = xDomain
        let tint = trend.latest.flag == .normal ? Theme.good : Theme.Metric.orange

        Chart {
            RectangleMark(
                xStart: .value("From", x.lowerBound),
                xEnd: .value("To", x.upperBound),
                yStart: .value("Low", trend.low ?? y.lowerBound),
                yEnd: .value("High", trend.high ?? y.upperBound)
            )
            .foregroundStyle(Theme.good.opacity(0.1))
            ForEach(trend.points) { point in
                LineMark(x: .value("Date", point.date), y: .value(trend.test, point.value))
                    .foregroundStyle(tint)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                PointMark(x: .value("Date", point.date), y: .value(trend.test, point.value))
                    .foregroundStyle(point.date == trend.last.date ? tint : (photoTheme?.soft ?? Theme.subtle))
                    .symbolSize(point.date == trend.last.date ? 70 : 40)
                    .annotation(position: .top, spacing: 4) {
                        Text(number(point.value))
                            .font(Typography.caption)
                            .foregroundStyle(point.date == trend.last.date ? (photoTheme?.cream ?? Theme.ink) : (photoTheme?.soft ?? Theme.subtle))
                    }
            }
        }
        .chartXScale(domain: x)
        .chartYScale(domain: y)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: trend.points.map(\.date)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(trend.test): " + trend.points.map { "\(number($0.value)) on \(shortDay($0.date))" }.joined(separator: ", "))
    }
}

/// A test with one result: the value against its range, and Care+ when it's out of range.
private struct SingleResultRow: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let trend: RecordTrends.TestTrend

    var body: some View {
        let latest = trend.latest
        let out = latest.flag != .normal
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle()
                    .fill(trend.category.color)
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(trend.test)
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    Text("\(shortDay(trend.last.date)) · normal \(latest.range) \(trend.unit)")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(Array(SexLabs.notes(latest).enumerated()), id: \.offset) { _, note in
                        Text(note.text)
                            .font(Typography.caption)
                            .foregroundStyle(note.color)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                Text(latest.display)
                    .font(Typography.subtext)
                    .foregroundStyle(out ? Theme.Metric.orange : (photoTheme?.cream ?? Theme.ink))
                    .fixedSize()
            }
            if out {
                CareTakeView(topic: .labTrend(trend))
            }
        }
        .padding(.vertical, 12)
    }
}

// MARK: - Prescriptions

/// The summary, then subtabs: Dose changes, Timeline (every medicine on a
/// timeline, Care+ on the list, medicines each month) and Uploads.
struct PrescriptionTrendsSection<Uploads: View>: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    enum Tab: Hashable { case changes, timeline, uploads }

    let documents: [MedicalDocument]
    @ViewBuilder let uploads: Uploads

    @State private var tab: Tab? = nil

    var body: some View {
        let summary = RecordTrends.prescriptions(in: documents)
        let current = tab ?? (summary.changes.isEmpty ? (summary.courses.isEmpty ? .uploads : .timeline) : .changes)

        VStack(alignment: .leading, spacing: 12) {
            if !summary.courses.isEmpty {
                TrendSummary(items: [
                    .init(value: summary.active.count, label: "Taking now", color: Theme.Card.prescriptions, symbol: "pills.fill"),
                    .init(value: summary.changes.count, label: "Dose changes", color: Theme.Metric.purple, symbol: "arrow.up.arrow.down"),
                    .init(value: summary.finished.count, label: "Finished", color: Theme.good, symbol: "checkmark"),
                ])
            }

            SubTabs(
                selection: Binding(get: { current }, set: { tab = $0 }),
                tabs: [
                    SubTab(value: .changes, title: "Dose changes", count: summary.changes.count),
                    SubTab(value: .timeline, title: "Timeline", count: summary.courses.count),
                    SubTab(value: .uploads, title: "Uploads"),
                ]
            )
            .padding(.top, 4)

            Group {
                switch current {
                case .changes:
                    if summary.changes.isEmpty {
                        TrendsNote(text: "Dose changes show up when a medicine is prescribed again at a different strength.")
                    } else {
                        ForEach(summary.changes) { change in
                            DoseChangeCard(change: change)
                        }
                    }
                case .timeline:
                    if summary.courses.isEmpty {
                        TrendsNote(text: "The timeline shows up once Care+ has read the medicines in your prescriptions.")
                    } else {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Your medicines, last 6 months")
                                .font(Typography.button)
                                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                                .accessibilityAddTraits(.isHeader)
                            MedicineTimeline(courses: summary.courses)
                            CareTakeView(topic: .medicines(summary))
                        }
                        .padding(18)
                        .adaptiveGlass(radius: 26, shadow: false)

                        ChartCard(title: "Medicines each month", trailing: "Taken at any point that month") {
                            MonthsChart(months: summary.months)
                        }
                    }
                case .uploads:
                    uploads
                }
            }
            .id(current)
            .transition(.opacity)
        }
        .animation(.snappy, value: current)
    }
}

/// How many medicines were taken at any point each month.
private struct MonthsChart: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let months: [RecordTrends.MonthCount]

    var body: some View {
        Chart(months) { month in
            BarMark(x: .value("Month", month.month, unit: .month), y: .value("Medicines", month.count), width: .ratio(0.5))
                .foregroundStyle(Theme.Card.prescriptions.gradient)
                .cornerRadius(6)
                .annotation(position: .top, spacing: 4) {
                    Text("\(month.count)")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                }
        }
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: .stride(by: .month)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated))
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
        }
        .frame(height: 130)
    }
}

/// One dose change: the strengths in big numbers, the dose as steps over time,
/// and Care+ on what it may mean.
private struct DoseChangeCard: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let change: RecordTrends.DoseChange

    private struct Step: Identifiable {
        let date: Date
        let amount: Double
        var id: Date { date }
    }

    var body: some View {
        let (title, symbol): (String, String) = switch change.direction {
        case .up: ("Dose up", "arrow.up")
        case .down: ("Dose down", "arrow.down")
        case .switched: ("Changed", "arrow.left.arrow.right")
        }
        let tint = Theme.Metric.purple

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "pills.fill")
                    .font(Typography.caption)
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(change.category.color, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(change.medicine)
                        .font(Typography.button)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    Text("For \(CareTopic.condition(of: change.category)) · \(shortDay(change.date))")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
                Spacer(minLength: 8)
                Label(title, systemImage: symbol)
                    .font(Typography.caption)
                    .foregroundStyle(tint)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(tint.opacity(0.12), in: Capsule())
                    .fixedSize()
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(change.from.strength)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                Image(systemName: "arrow.right")
                    .font(Typography.subtext)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                Text(change.to.strength)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            }
            .font(Typography.numeral(28))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(change.from.strength) to \(change.to.strength)")

            if let from = change.from.amount, let to = change.to.amount {
                let steps = [
                    Step(date: change.from.start, amount: from),
                    Step(date: change.to.start, amount: to),
                    Step(date: .now, amount: to),
                ]
                Chart(steps) { step in
                    LineMark(x: .value("Date", step.date), y: .value("Dose", step.amount))
                        .interpolationMethod(.stepEnd)
                        .foregroundStyle(tint)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    AreaMark(x: .value("Date", step.date), yStart: .value("Base", 0), yEnd: .value("Dose", step.amount))
                        .interpolationMethod(.stepEnd)
                        .foregroundStyle(tint.opacity(0.1))
                }
                .chartYScale(domain: 0...(max(from, to) * 1.25))
                .chartYAxis {
                    AxisMarks(position: .leading, values: [from, to]) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [1, 4]))
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle).opacity(0.4))
                        AxisValueLabel {
                            if let amount = value.as(Double.self) {
                                Text(number(amount))
                                    .font(Typography.caption)
                                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: [change.from.start, change.to.start]) { _ in
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                }
                .frame(height: 90)
                .accessibilityHidden(true)
            }

            Text("Now: \(change.to.instructions)")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)

            CareTakeView(topic: .doseChange(change))
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 26, shadow: false)
    }
}

/// Every medicine as a bar from when it started to when it ends (to today while
/// ongoing), coloured by what it's for, with today marked.
private struct MedicineTimeline: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let courses: [RecordTrends.Course]

    /// One medicine (every course of it in the last 6 months, joined): its days, its colour and dates.
    private struct Medicine {
        let name: String
        let days: Int
        let color: Color
        let start: Date
        let end: Date?
        let ongoing: Bool
    }

    @State private var picked = 0

    /// The last 6 months' medicines as Construct Design's donut (`DialDonut`, as in Finance): a slice per
    /// medicine, sized by the days it was taken. Spin the ring; the slice under the notch lights up in its
    /// category's colour and the middle shows its days and share. Under it, that medicine's dates.
    var body: some View {
        let list = Self.medicines(courses)
        VStack(spacing: 14) {
            DialDonut(
                title: "Your medicines, last 6 months",
                slices: list.map { DialDonut.Slice(label: $0.name, value: $0.days, color: $0.color) },
                amount: { "\($0) day\($0 == 1 ? "" : "s")" },
                onSelect: { picked = $0 }
            )
            if let medicine = list.indices.contains(picked) ? list[picked] : list.first {
                HStack(spacing: 8) {
                    Circle().fill(medicine.color).frame(width: 8, height: 8)
                    Text(medicine.ongoing ? "Taking now · since \(Self.day(medicine.start))" : "Finished · \(Self.day(medicine.start)) to \(Self.day(medicine.end ?? .now))")
                        .font(Typography.caption)
                        .foregroundStyle(medicine.ongoing ? (photoTheme?.cream ?? Theme.ink) : (photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .contentTransition(.opacity)
                .animation(.snappy, value: picked)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private static func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated)) }

    /// Each medicine once, most days first, its courses joined.
    private static func medicines(_ courses: [RecordTrends.Course]) -> [Medicine] {
        let calendar = Calendar.current
        let from = calendar.date(byAdding: .month, value: -6, to: .now) ?? .now
        let shown = courses.filter { ($0.end ?? .now) >= from }
        var order: [String] = []
        var grouped: [String: [RecordTrends.Course]] = [:]
        for course in shown {
            if grouped[course.name] == nil { order.append(course.name) }
            grouped[course.name, default: []].append(course)
        }
        return order.compactMap { name -> Medicine? in
            guard let group = grouped[name], let first = group.first else { return nil }
            let days = group.reduce(0) { sum, course in
                let start = max(course.start, from), end = min(course.end ?? .now, .now)
                return sum + max(1, calendar.dateComponents([.day], from: start, to: end).day ?? 0)
            }
            let ongoing = group.contains { $0.isOngoing }
            let start = group.map(\.start).min() ?? first.start
            let end = ongoing ? nil : group.compactMap(\.end).max()
            return Medicine(name: name, days: days, color: first.category.color, start: start, end: end, ongoing: ongoing)
        }
        .sorted { $0.days > $1.days }
    }
}
