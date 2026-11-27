import SwiftUI

/// A stack of cards: the front one in full, the next two peeking 16pt above it at
/// 94% and 88%. Swipe the front card sideways (it follows the finger and tilts) to
/// bring the next forward, wrapping round; tap it to open. Any number of cards:
/// those further back wait hidden behind the third. Dots under it show which is in
/// front. Lab Reports and Prescriptions ("Latest") and Personal Challenges use it.
struct PeekDeck<Item: Identifiable, Card: View>: View {
    let items: [Item]
    let onOpen: (Item) -> Void
    /// What VoiceOver reads for the front card.
    let label: (Item) -> String
    /// The front card's dot.
    let tint: (Item) -> Color
    /// Told which card is in front: when it appears and whenever another comes forward.
    let onFront: (Item) -> Void
    let card: (Item, _ position: Int, _ count: Int) -> Card

    init(
        items: [Item],
        onOpen: @escaping (Item) -> Void,
        label: @escaping (Item) -> String,
        tint: @escaping (Item) -> Color = { _ in Theme.ink },
        onFront: @escaping (Item) -> Void = { _ in },
        @ViewBuilder card: @escaping (Item, _ position: Int, _ count: Int) -> Card
    ) {
        self.items = items
        self.onOpen = onOpen
        self.label = label
        self.tint = tint
        self.onFront = onFront
        self.card = card
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var front = 0
    @State private var drag: CGFloat = 0

    private let peek: CGFloat = 16
    /// How many cards show: the front and two behind it.
    private let layers = 3
    /// Above this many cards the dots become a count.
    private let dotLimit = 12

    var body: some View {
        let count = items.count
        let current = count == 0 ? 0 : min(front, count - 1)
        VStack(spacing: 12) {
            ZStack(alignment: .bottom) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let depth = (index - current + count) % max(count, 1)
                    let shown = min(depth, layers - 1)
                    card(item, index + 1, count)
                        .scaleEffect(1 - CGFloat(shown) * 0.06, anchor: .top)
                        .offset(y: -CGFloat(shown) * peek)
                        .offset(x: depth == 0 ? drag : 0)
                        .rotationEffect(.degrees(depth == 0 ? Double(drag / 24) : 0), anchor: .bottom)
                        .brightness(-Double(shown) * 0.03)
                        .opacity(depth < layers ? 1 : 0)
                        .zIndex(Double(count - depth))
                        .allowsHitTesting(depth == 0)
                }
            }
            .padding(.top, peek * CGFloat(min(max(count - 1, 0), layers - 1)))
            .contentShape(Rectangle())
            .onTapGesture {
                if items.indices.contains(current) { onOpen(items[current]) }
            }
            // Simultaneous, so the page still scrolls; only sideways drags move the card.
            .simultaneousGesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { value in
                        if abs(value.translation.width) > abs(value.translation.height) { drag = value.translation.width }
                    }
                    .onEnded { value in
                        let moved = value.translation.width + value.predictedEndTranslation.width * 0.2
                        let sideways = abs(value.translation.width) > abs(value.translation.height)
                        if sideways, abs(moved) > 90, count > 1 {
                            withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.25)) {
                                front = (current + (moved < 0 ? 1 : count - 1)) % count
                                drag = 0
                            }
                        } else {
                            withAnimation(.spring(duration: 0.35, bounce: 0.3)) { drag = 0 }
                        }
                    }
            )
            .sensoryFeedback(.selection, trigger: front)

            if count > 1 {
                Group {
                    if count <= dotLimit {
                        HStack(spacing: 6) {
                            ForEach(0..<count, id: \.self) { index in
                                Capsule()
                                    .fill(index == current ? tint(items[current]) : Theme.Metric.track)
                                    .frame(width: index == current ? 18 : 6, height: 6)
                            }
                        }
                    } else {
                        Text("\(current + 1) of \(count)")
                            .font(Typography.caption)
                            .monospacedDigit()
                            .foregroundStyle(Theme.subtle)
                            .contentTransition(.numericText())
                    }
                }
                .animation(.snappy, value: current)
                .accessibilityHidden(true)
            }
        }
        .onChange(of: count) { front = min(front, max(count - 1, 0)) }
        .onChange(of: current, initial: true) { if items.indices.contains(current) { onFront(items[current]) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(items.indices.contains(current) ? "\(label(items[current])), \(current + 1) of \(count)" : "")
        .accessibilityHint("Swipe up or down to see the others. Double-tap to open.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAdjustableAction { direction in
            guard count > 1 else { return }
            front = direction == .increment ? (current + 1) % count : (current + count - 1) % count
        }
        .accessibilityAction { if items.indices.contains(current) { onOpen(items[current]) } }
    }
}
