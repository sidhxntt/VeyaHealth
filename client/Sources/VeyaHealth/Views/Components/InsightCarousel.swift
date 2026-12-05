import SwiftUI

/// Five insight cards that snap into place, the next one peeking in from the
/// right, with purple page dots under them. Used on the Overall Health Profile
/// and on Daily Metrics › Overview. See DESIGN.md › Overall Health Profile.
struct InsightCarousel: View {
    let insights: [HealthInsight]
    /// Card height: 320 on the Health Profile, shorter where space is tighter.
    var height: CGFloat = 320
    /// The screen's side margin. The carousel bleeds past it to the edges.
    var margin: CGFloat = ScreenLayout.margin
    /// Shows Care+'s take on the card in view under the dots.
    var showsCare = false

    @State private var insightID: String?
    @Environment(\.photoTheme) private var photoTheme

    var body: some View {
        let current = insightID ?? insights.first?.id
        VStack(spacing: 12) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(Array(insights.enumerated()), id: \.element.id) { index, insight in
                        InsightCard(
                            insight: insight,
                            colors: Theme.Profile.insightGradients[index % Theme.Profile.insightGradients.count]
                        )
                        .containerRelativeFrame(.horizontal) { length, _ in
                            length - 2 * margin - 28
                        }
                        .id(insight.id)
                        .scrollTransition(.interactive, axis: .horizontal) { card, phase in
                            card
                                .scaleEffect(phase.isIdentity ? 1 : 0.94)
                                .opacity(phase.isIdentity ? 1 : 0.75)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $insightID)
            .contentMargins(.horizontal, margin, for: .scrollContent)
            .scrollIndicators(.hidden)
            .frame(height: height)
            // Bleed to the screen edges so the next card shows past the margin.
            .padding(.horizontal, -margin)
            .sensoryFeedback(.selection, trigger: insightID)

            HStack(spacing: 6) {
                ForEach(insights) { insight in
                    Circle()
                        .fill(insight.id == current ? (photoTheme?.cream ?? Theme.Metric.purple) : (photoTheme.map { $0.cream.opacity(0.25) } ?? Theme.Metric.track))
                        .frame(width: 6, height: 6)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Insight \((insights.firstIndex { $0.id == current } ?? 0) + 1) of \(insights.count)")

            if showsCare, let insight = insights.first(where: { $0.id == current }) {
                CareTakeView(topic: .metrics(insight))
                    .id(insight.id)
                    .transition(.opacity)
            }
        }
        .animation(.snappy, value: current)
    }
}

/// One insight on its gradient: the finding in `Typography.title`, the numbers
/// behind it in `caption`, and a capsule when it uses sample data.
struct InsightCard: View {
    let insight: HealthInsight
    let colors: [Color]
    /// On a photograph too, the whole card is its colour (5 Dec, at the user's ask; it was glass with a short bar).
    @Environment(\.photoTheme) private var photoTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(insight.text)
                .font(Typography.title)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            Text(insight.detail)
                .font(Typography.caption)
                .opacity(0.9)
                .fixedSize(horizontal: false, vertical: true)
            if insight.showsSampleLabel {
                Text("Uses sample sleep and activity data")
                    .font(Typography.caption)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.2), in: Capsule())
            }
        }
        .foregroundStyle(photoTheme?.cream ?? .white)
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(InsightGround(colors: colors, photo: photoTheme != nil))
        .accessibilityElement(children: .combine)
    }
}

/// The card's ground: its gradient, on a photograph as well (5 Dec), with a soft shadow there so it sits on it.
private struct InsightGround: ViewModifier {
    let colors: [Color]
    let photo: Bool
    func body(content: Content) -> some View {
        content
            .background(
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 28, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(.white.opacity(0.18), lineWidth: 1)
            )
            .shadow(color: .black.opacity(photo ? 0.28 : 0), radius: 18, y: 12)
    }
}
