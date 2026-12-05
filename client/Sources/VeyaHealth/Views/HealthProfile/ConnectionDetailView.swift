import Charts
import Inject
import SwiftUI

/// One Health Profile connection in full: what it joins, what it means for the
/// score, the charts behind it, what to do, and the connections it's linked to
/// (tapping one shows it here). Opened as a sheet from a connection card.
/// See DESIGN.md › Overall Health Profile › Connection detail.
struct ConnectionDetailView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @State private var current: CrossInsight
    let profile: CrossProfile
    /// Opens Care+ about a topic; the presenter closes the sheet first.
    var onAskCare: (CareTopic) -> Void = { _ in }

    init(insight: CrossInsight, profile: CrossProfile, onAskCare: @escaping (CareTopic) -> Void = { _ in }) {
        _current = State(initialValue: insight)
        self.profile = profile
        self.onAskCare = onAskCare
    }

    private var linked: [CrossInsight] {
        current.linked.compactMap { id in profile.insights.first { $0.id == id } }
    }

    var body: some View {
        let style = EffectStyle(current.effect)
        let points = Int(current.points.rounded())

        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 0).id("top")

                    HStack {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark")
                                .font(Typography.subtext)
                                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                                .frame(width: 40, height: 40)
                                .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.7)), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Close")
                        Spacer()
                        EffectTag(effect: current.effect, points: points)
                    }

                    HStack(spacing: 10) {
                        SourceStack(sources: current.sources, size: 32, you: current.fromProfile)
                        Text(current.sourceTitles)
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 22)

                    Text(current.title)
                        .font(Typography.cardTitle)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 12)
                        .accessibilityAddTraits(.isHeader)

                    Text(current.detail)
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)

                    CareTakeView(topic: .connection(current))
                        .padding(.top, 16)

                    facts(points: points, style: style)
                        .padding(.top, 12)

                    ForEach(current.charts) { chart in
                        ChartCard(title: chart.title) {
                            InsightChartView(chart: chart)
                            if let note = chart.note {
                                Text(note)
                                    .font(Typography.caption)
                                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.top, 12)
                    }

                    advice(style: style)
                        .padding(.top, 12)

                    if !linked.isEmpty {
                        Text("Linked connections")
                            .font(Typography.button)
                            .padding(.top, 28)
                            .accessibilityAddTraits(.isHeader)
                        Text("They share a record, a test, a kind of symptom or a metric with this one.")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 4)
                        VStack(spacing: 8) {
                            ForEach(linked) { other in
                                Button {
                                    withAnimation(.snappy) { current = other }
                                    withAnimation(.snappy) { proxy.scrollTo("top", anchor: .top) }
                                } label: {
                                    ConnectionLinkRow(insight: other, showsSources: true)
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint("Shows that connection")
                            }
                        }
                        .padding(.top, 12)
                    }

                    AsyncButton(label: "Ask Care+", leadingSymbol: "sparkles", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false) {
                        onAskCare(.connection(current))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 28)

                    if current.showsSampleLabel {
                        Label("Sleep, steps and heart rate here are sample numbers, not yours. Connect Apple Health in Daily Metrics to use your own.", systemImage: "info.circle")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 14)
                    }
                }
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.top, 20)
                .padding(.bottom, 36)
            }
            .scrollIndicators(.hidden)
        }
        .skyBackground(.myHealth)
        .environment(\.openCare, OpenCare { topic in onAskCare(topic) })
        .preferredColorScheme(photoTheme == nil ? .light : .dark)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
        .sensoryFeedback(.selection, trigger: current.id)
        .enableInjection()
    }

    /// Score points, how many sources, how many links.
    private func facts(points: Int, style: EffectStyle) -> some View {
        HStack(spacing: 0) {
            fact(points == 0 ? "0" : "\(points > 0 ? "+" : "−")\(abs(points))", label: "Score points", color: points == 0 ? (photoTheme?.cream ?? Theme.ink) : style.color)
            Rectangle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.08)).frame(width: 1, height: 36)
            fact("\(current.sources.count + (current.fromProfile ? 1 : 0))", label: "Sources", color: (photoTheme?.cream ?? Theme.ink))
            Rectangle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.08)).frame(width: 1, height: 36)
            fact("\(linked.count)", label: "Linked", color: (photoTheme?.cream ?? Theme.ink))
        }
        .padding(.vertical, 14)
        .adaptiveGlass(radius: 22, shadow: false)
    }

    private func fact(_ value: String, label: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(Typography.numeral(22))
                .foregroundStyle(color)
            Text(label)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// What to do with it, by kind.
    private func advice(style: EffectStyle) -> some View {
        let text: String
        switch current.effect {
        case .watch:
            text = "Keep logging how you feel and bring this up at your next appointment. Don't start, stop or change a medicine on your own."
        case .helping:
            text = "This is working in your favour. Keep it up, and keep logging so the profile can tell if it changes."
        case .neutral:
            text = "Context like this helps rule causes in or out. It doesn't move your score."
        }
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: style.symbol)
                .font(Typography.subtext)
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(style.color, in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(style.advice)
                    .font(Typography.subtext)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                Text(text)
                    .font(Typography.subtext)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(style.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

// MARK: - Charts

/// Draws one chart of a connection.
struct InsightChartView: View {
    let chart: InsightChart

    var body: some View {
        switch chart.kind {
        case let .daily(series): DailyChart(series: series)
        case let .labs(changes, event, label): LabChanges(changes: changes, event: event, eventLabel: label)
        case let .ranges(values): RangeList(values: values)
        case let .timeline(timeline): NoteTimelineChart(timeline: timeline)
        }
    }
}

private func format(_ value: Double, _ metric: ProfileMetric) -> String {
    switch metric {
    case .sleep:
        let minutes = Int((value * 60).rounded())
        return "\(minutes / 60)h \(minutes % 60)m"
    case .steps: return Int(value.rounded()).formatted()
    case .heart: return "\(Int(value.rounded())) bpm"
    }
}

private func number(_ value: Double) -> String {
    value.rounded() == value ? value.formatted(.number.precision(.fractionLength(0))) : value.formatted(.number.precision(.fractionLength(1)))
}

/// A small legend entry: a swatch and a label.
private struct LegendItem: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    enum Swatch { case block(Color), line(Color), dashed(Color) }
    let swatch: Swatch
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            switch swatch {
            case let .block(color):
                RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 12, height: 12)
            case let .line(color):
                Capsule().fill(color).frame(width: 16, height: 3)
            case let .dashed(color):
                HStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { _ in Capsule().fill(color).frame(width: 4, height: 2) }
                }
            }
            Text(text)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A Daily Metrics measure day by day: bars (or a line over long stretches),
/// marked days in orange, averages as lines across their stretch, and a dashed
/// line where a prescription started.
private struct DailyChart: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let series: ProfileSeries

    private func averageColor(_ index: Int) -> Color {
        if series.markedLabel != nil { return index == 0 ? Theme.Metric.orange : (photoTheme?.cream ?? Theme.ink) }
        return index == 0 ? (photoTheme?.soft ?? Theme.subtle) : (photoTheme?.cream ?? Theme.ink)
    }

    private var domain: ClosedRange<Double> {
        let values = series.points.map(\.value) + series.averages.map(\.value)
        let low = values.min() ?? 0, high = values.max() ?? 1
        switch series.metric {
        case .steps: return 0...(high * 1.12)
        case .sleep: return max(0, low - 0.75)...(high + 0.5)
        case .heart: return max(0, low - 4)...(high + 3)
        }
    }

    var body: some View {
        let color = series.metric.color
        let dense = series.points.count > 45
        let lower = domain.lowerBound

        VStack(alignment: .leading, spacing: 12) {
            Chart {
                ForEach(series.points) { point in
                    if dense {
                        AreaMark(x: .value("Day", point.date, unit: .day), yStart: .value("Base", lower), yEnd: .value(series.metric.title, point.value))
                            .foregroundStyle(LinearGradient(colors: [color.opacity(0.25), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.catmullRom)
                        LineMark(x: .value("Day", point.date, unit: .day), y: .value(series.metric.title, point.value))
                            .foregroundStyle(color.opacity(0.8))
                            .lineStyle(StrokeStyle(lineWidth: 1.5))
                            .interpolationMethod(.catmullRom)
                    } else {
                        BarMark(x: .value("Day", point.date, unit: .day), yStart: .value("Base", lower), yEnd: .value(series.metric.title, point.value), width: .ratio(0.62))
                            .foregroundStyle(point.marked ? Theme.Metric.orange : color.opacity(series.markedLabel == nil ? 0.75 : 0.3))
                            .cornerRadius(3)
                    }
                }
                ForEach(Array(series.averages.enumerated()), id: \.offset) { index, average in
                    RuleMark(xStart: .value("Start", average.start), xEnd: .value("End", average.end), y: .value("Average", average.value))
                        .foregroundStyle(averageColor(index))
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }
                if let event = series.event {
                    RuleMark(x: .value("Started", event))
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink).opacity(0.55))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                }
            }
            .chartYScale(domain: domain)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [1, 4]))
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle).opacity(0.4))
                    AxisValueLabel {
                        if let number = value.as(Double.self) {
                            Text(format(number, series.metric))
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
            }
            .frame(height: 170)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibility)

            FlowLayout(spacing: 12) {
                if let label = series.markedLabel {
                    LegendItem(swatch: .block(Theme.Metric.orange), text: label)
                }
                ForEach(Array(series.averages.enumerated()), id: \.offset) { index, average in
                    LegendItem(swatch: .line(averageColor(index)), text: "\(average.label) \(format(average.value, series.metric))")
                }
                if let label = series.eventLabel {
                    LegendItem(swatch: .dashed((photoTheme?.cream ?? Theme.ink).opacity(0.55)), text: "\(label) started")
                }
            }
        }
    }

    private var accessibility: String {
        let averages = series.averages.map { "\($0.label) \(format($0.value, series.metric))" }.joined(separator: ", ")
        return "\(series.metric.title) by day. \(averages)"
    }
}

/// Each test before and after, on its own small chart with the normal range
/// shaded and a dashed line where the prescription started.
private struct LabChanges: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let changes: [LabChange]
    let event: Date?
    let eventLabel: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: changes.count == 1 ? 1 : 2), spacing: 10) {
                ForEach(changes) { change in
                    LabTile(change: change, event: event, tall: changes.count == 1)
                }
            }
            FlowLayout(spacing: 12) {
                LegendItem(swatch: .block(Theme.good.opacity(0.25)), text: "Normal range")
                if let eventLabel {
                    LegendItem(swatch: .dashed((photoTheme?.cream ?? Theme.ink).opacity(0.55)), text: "\(eventLabel) started")
                }
            }
        }
    }
}

private struct LabTile: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let change: LabChange
    let event: Date?
    let tall: Bool

    private var inRange: Bool {
        if let high = change.high, change.after > high { return false }
        if let low = change.low, change.after < low { return false }
        return true
    }

    private var yDomain: ClosedRange<Double> {
        let values = [change.before, change.after, change.low, change.high].compactMap { $0 }
        let low = values.min() ?? 0, high = values.max() ?? 1
        let pad = max((high - low) * 0.18, abs(high) * 0.04, 0.1)
        return (low - pad)...(high + pad)
    }

    private var xDomain: ClosedRange<Date> {
        let span = max(change.afterDate.timeIntervalSince(change.beforeDate), 86_400)
        return change.beforeDate.addingTimeInterval(-span * 0.12)...change.afterDate.addingTimeInterval(span * 0.12)
    }

    var body: some View {
        let tint = inRange ? Theme.good : Theme.Metric.orange
        let y = yDomain, x = xDomain

        VStack(alignment: .leading, spacing: 6) {
            Text(change.test)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(number(change.before))
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                Image(systemName: "arrow.right")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                Text(number(change.after))
                    .foregroundStyle(tint)
            }
            .font(Typography.numeral(22))
            Text(change.unit)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))

            Chart {
                RectangleMark(
                    xStart: .value("From", x.lowerBound),
                    xEnd: .value("To", x.upperBound),
                    yStart: .value("Low", change.low ?? y.lowerBound),
                    yEnd: .value("High", change.high ?? y.upperBound)
                )
                .foregroundStyle(Theme.good.opacity(0.12))
                if let event, x.contains(event) {
                    RuleMark(x: .value("Started", event))
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink).opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                }
                LineMark(x: .value("Date", change.beforeDate), y: .value(change.test, change.before))
                    .foregroundStyle(tint)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                LineMark(x: .value("Date", change.afterDate), y: .value(change.test, change.after))
                    .foregroundStyle(tint)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                PointMark(x: .value("Date", change.beforeDate), y: .value(change.test, change.before))
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .symbolSize(40)
                PointMark(x: .value("Date", change.afterDate), y: .value(change.test, change.after))
                    .foregroundStyle(tint)
                    .symbolSize(60)
            }
            .chartXScale(domain: x)
            .chartYScale(domain: y)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: tall ? 120 : 76)

            HStack {
                Text(change.beforeDate.formatted(.dateTime.day().month(.abbreviated)))
                Spacer(minLength: 4)
                Text(change.afterDate.formatted(.dateTime.day().month(.abbreviated)))
            }
            .font(Typography.caption)
            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.65)), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(change.test): \(number(change.before)) to \(number(change.after)) \(change.unit), \(inRange ? "in range" : "out of range")")
    }
}

/// Each result as a dot on a scale, with the normal range in green.
private struct RangeList: View {
    let values: [LabValue]

    var body: some View {
        VStack(spacing: 18) {
            ForEach(values) { value in
                RangeGauge(value: value)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct RangeGauge: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let value: LabValue

    private var scale: (low: Double, high: Double) {
        let bounds = [value.value, value.low, value.high].compactMap { $0 }
        let low = bounds.min() ?? 0, high = bounds.max() ?? 1
        let pad = max((high - low) * 0.35, abs(high) * 0.1, 0.1)
        return (max(0, low - pad), high + pad)
    }

    var body: some View {
        let tint = value.flag == .normal ? Theme.good : Theme.Metric.orange
        let s = scale

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(value.test)
                    .font(Typography.subtext)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Text(value.display)
                    .font(Typography.subtext)
                    .foregroundStyle(tint)
            }
            GeometryReader { geo in
                let width = geo.size.width
                let x = { (v: Double) -> CGFloat in CGFloat((v - s.low) / (s.high - s.low)) * width }
                let bandStart = x(value.low ?? s.low)
                let bandEnd = x(value.high ?? s.high)
                ZStack(alignment: .leading) {
                    Capsule().fill((photoTheme?.cream ?? Theme.ink).opacity(0.07)).frame(height: 10)
                    Capsule().fill(Theme.good.opacity(0.4))
                        .frame(width: max(bandEnd - bandStart, 6), height: 10)
                        .offset(x: bandStart)
                    Circle()
                        .fill(tint)
                        .frame(width: 20, height: 20)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                        .offset(x: min(max(x(value.value) - 10, 0), width - 20))
                }
                .frame(height: 20)
            }
            .frame(height: 20)
            HStack {
                Text(value.flag == .normal ? "In range" : (value.flag == .high ? "Above range" : "Below range"))
                    .foregroundStyle(tint)
                Spacer()
                Text("Normal \(value.range) \(value.unit)")
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
            .font(Typography.caption)
            ForEach(Array(SexLabs.notes(value).enumerated()), id: \.offset) { _, note in
                Text(note.text)
                    .font(Typography.caption)
                    .foregroundStyle(note.color)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value.test) \(value.display), normal \(value.range). \(value.flag == .normal ? "In range" : "Out of range")")
    }
}

/// Symptom notes on a date line, one row per kind, with a dashed line where a
/// prescription started (or a report was taken) and the counts either side.
private struct NoteTimelineChart: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let timeline: NoteTimeline

    var body: some View {
        let categories = Array(Set(timeline.notes.map(\.category))).sorted { $0.title < $1.title }
        let before = timeline.event.map { event in timeline.notes.filter { $0.date < event }.count }
        let after = timeline.event.map { event in timeline.notes.filter { $0.date >= event }.count }

        VStack(alignment: .leading, spacing: 12) {
            if let before, let after, timeline.event != timeline.start {
                HStack(spacing: 10) {
                    countTile("\(before)", label: "Before")
                    Image(systemName: "arrow.right")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    countTile("\(after)", label: "Since")
                }
            }

            Chart {
                if let event = timeline.event {
                    RuleMark(x: .value("Started", event))
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink).opacity(0.55))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                }
                ForEach(timeline.notes) { note in
                    PointMark(x: .value("Day", note.date), y: .value("Kind", note.category.title))
                        .symbol {
                            Image(systemName: note.category.symbol)
                                .font(Typography.caption)
                                .foregroundStyle(.white)
                                .frame(width: 26, height: 26)
                                .background(note.category.color, in: Circle())
                                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                        }
                }
            }
            .chartXScale(domain: timeline.start...max(timeline.end, timeline.start.addingTimeInterval(86_400)))
            .chartYScale(domain: categories.isEmpty ? ["Notes"] : categories.map(\.title))
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [1, 4]))
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle).opacity(0.4))
                    AxisValueLabel()
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
            }
            .chartPlotStyle { plot in plot.padding(.horizontal, 14) }
            .frame(height: CGFloat(max(categories.count, 1)) * 46 + 36)
            .overlay {
                if timeline.notes.isEmpty {
                    Text("No notes in this stretch")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(timeline.notes.count) notes between \(timeline.start.formatted(date: .abbreviated, time: .omitted)) and \(timeline.end.formatted(date: .abbreviated, time: .omitted))")

            if let label = timeline.eventLabel {
                LegendItem(swatch: .dashed((photoTheme?.cream ?? Theme.ink).opacity(0.55)), text: timeline.event == timeline.start ? "\(label) taken" : "\(label) started")
            }
        }
    }

    private func countTile(_ value: String, label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(value)
                .font(Typography.numeral(22))
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            Text(label)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.65)), in: Capsule())
        .accessibilityElement(children: .combine)
    }
}
