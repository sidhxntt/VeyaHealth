import Charts
import SwiftUI

/// Resting (purple) and active (orange, with a soft fill) heart rate, Jan–Jul.
struct HeartRateChart: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let points: [HeartRatePoint]
    let months: [String]
    var highlight: Int? = nil
    /// A black pill above the highlighted point, e.g. "121 bpm · Saturday run".
    var annotation: String? = nil

    var body: some View {
        Chart {
            ForEach(points) { point in
                AreaMark(
                    x: .value("Time", point.index),
                    yStart: .value("Base", 40),
                    yEnd: .value("Active", point.active)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [Theme.Metric.orange.opacity(0.28), Theme.Metric.orange.opacity(0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .interpolationMethod(.catmullRom)

                LineMark(
                    x: .value("Time", point.index),
                    y: .value("BPM", point.active),
                    series: .value("Series", "Active")
                )
                .foregroundStyle(Theme.Metric.orange)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .interpolationMethod(.catmullRom)

                LineMark(
                    x: .value("Time", point.index),
                    y: .value("BPM", point.resting),
                    series: .value("Series", "Resting")
                )
                .foregroundStyle(Theme.Metric.purple)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .interpolationMethod(.catmullRom)
            }

            if let highlight, let point = points.first(where: { $0.index == highlight }) {
                PointMark(x: .value("Time", point.index), y: .value("BPM", point.active))
                    .symbol {
                        Circle()
                            .fill(.white)
                            .frame(width: 12, height: 12)
                            .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                    }
                    .annotation(position: .top, spacing: 8, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        if let annotation {
                            Text(annotation)
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.deep ?? .white))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background((photoTheme?.cream ?? Theme.ink), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .fixedSize()
                        }
                    }
            }
        }
        .chartXScale(domain: 0...12)
        .chartYScale(domain: 40...130)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: Array(stride(from: 0, through: 12, by: 2))) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [1, 5]))
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle).opacity(0.5))
                AxisValueLabel {
                    if let index = value.as(Int.self), months.indices.contains(index / 2) {
                        Text(months[index / 2])
                            .font(Typography.caption)
                            .foregroundStyle(index == highlight ? (photoTheme?.cream ?? Theme.ink) : (photoTheme?.soft ?? Theme.subtle))
                    }
                }
            }
        }
        .chartLegend(.hidden)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Resting and active heart rate, January to July")
    }
}
