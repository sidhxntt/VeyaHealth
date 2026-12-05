import Charts
import SwiftUI

// Building blocks for the Daily Metrics tabs. See DESIGN.md › Daily Metrics.

extension MetricsTab {
    /// Each tab's colour: its navbar pill, icons and charts.
    var color: Color {
        switch self {
        case .overview: Theme.ink
        case .sleep: Theme.Metric.purple
        case .activity: Theme.Metric.orange
        case .vitals: Theme.Metric.red
        }
    }

    var icon: String {
        switch self {
        case .overview: "square.grid.2x2.fill"
        case .sleep: "moon.zzz.fill"
        case .activity: "flame.fill"
        case .vitals: "heart.fill"
        }
    }
}

/// Floating glass navbar along the bottom: Overview, Sleep, Activity, Vitals.
/// The current tab is a pill in its colour with its name; the rest are icons.
struct MetricsNavBar: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    @Binding var selection: MetricsTab
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(MetricsTab.allCases) { tab in
                let isOn = tab == selection
                Button {
                    withAnimation(.spring(duration: 0.35, bounce: 0.2)) { selection = tab }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: tab.icon)
                            .font(Typography.subtext)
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
                            Capsule()
                                .fill(photoTheme?.cream ?? tab.color)
                                .matchedGeometryEffect(id: "pill", in: namespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 64)
        .background {
            // On a photograph: the photograph's glass, the picked tab cream with deep words (5 Dec).
            Capsule()
                .fill(photoTheme.map { $0.deep.opacity(0.35) } ?? .white.opacity(0.55))
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(photoTheme.map { $0.cream.opacity(0.16) } ?? .white.opacity(0.75), lineWidth: 1))
                .shadow(color: (photoTheme?.deep ?? Theme.ink).opacity(0.16), radius: 20, y: 14)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 4)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// The top of a tab: an eyebrow, the big number with its unit, a line under it,
/// and the tab's art on the right.
struct MetricsHero<Art: View>: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let eyebrow: String
    let value: String
    var unit: String? = nil
    let line: String
    var color: Color = Sky.metrics.eyebrow
    @ViewBuilder let art: Art

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                Eyebrow(eyebrow, color: color)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(value)
                        .font(Typography.numeral(48))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if let unit {
                        Text(unit)
                            .font(Typography.button)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                Text(line)
                    .font(Typography.subtext)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            art
                .accessibilityHidden(true)
        }
    }
}

/// A small glass tile: tinted icon and label, the value, and a note.
struct MetricTile<Accessory: View>: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let label: String
    let value: String
    var unit: String? = nil
    let note: String
    let symbol: String
    let tint: Color
    @ViewBuilder var accessory: Accessory

    var body: some View {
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
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(Typography.numeral(22))
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                if let unit {
                    Text(unit)
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
                Spacer(minLength: 0)
                accessory
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            Text(note)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 22)
        .accessibilityElement(children: .combine)
    }
}

extension MetricTile where Accessory == EmptyView {
    init(label: String, value: String, unit: String? = nil, note: String, symbol: String, tint: Color) {
        self.init(label: label, value: value, unit: unit, note: note, symbol: symbol, tint: tint) { EmptyView() }
    }
}

/// Two-column grid of tiles.
struct TileGrid<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            content
        }
    }
}

/// Concentric rings, outermost first, each drawing in after the last.
struct StackedRings: View {
    let rings: [(progress: Double, color: Color)]
    var lineWidth: CGFloat = 12

    var body: some View {
        ZStack {
            ForEach(Array(rings.enumerated()), id: \.offset) { index, ring in
                ProgressRing(progress: ring.progress, lineWidth: lineWidth, color: ring.color, track: ring.color.opacity(0.15), delay: Double(index) * 0.12)
                    .padding(CGFloat(index) * (lineWidth + 3))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A legend row for rings and stages: dot, name, value and an optional detail.
struct LegendRow: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let color: Color
    let name: String
    let value: String
    var detail: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(name)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            Spacer(minLength: 4)
            Text(value)
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            if let detail {
                Text(detail)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .frame(minWidth: 34, alignment: .trailing)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A smooth line through a week of values, with a dot on the latest.
struct TrendLine: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let values: [Double]
    var color: Color = Theme.ink

    var body: some View {
        GeometryReader { geo in
            let low = values.min() ?? 0
            let span = max((values.max() ?? 1) - low, 0.0001)
            let points = values.enumerated().map { index, value in
                CGPoint(
                    x: geo.size.width * CGFloat(index) / CGFloat(max(values.count - 1, 1)),
                    y: geo.size.height - 3 - (geo.size.height - 6) * CGFloat((value - low) / span)
                )
            }
            ZStack(alignment: .topLeading) {
                SmoothPath(points: points)
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                if let last = points.last {
                    Circle().fill(color).frame(width: 6, height: 6).position(last)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A green (or tinted) capsule label: "Normal", "Good".
struct StatusChip: View {
    let text: String
    var color: Color = Theme.good

    var body: some View {
        Text(text)
            .font(Typography.caption)
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
    }
}

/// Short weekday names for the last `count` days, ending today: "Tue" … "Mon".
func recentWeekdays(_ count: Int = 7) -> [String] {
    let calendar = Calendar.current
    return (0..<count).reversed().map { offset in
        let day = calendar.date(byAdding: .day, value: -offset, to: .now) ?? .now
        return day.formatted(.dateTime.weekday(.abbreviated))
    }
}
