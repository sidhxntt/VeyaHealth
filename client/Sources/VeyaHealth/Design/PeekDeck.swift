import SwiftUI

/// A stack of cards: the front one in full, the next two peeking 16pt above it at
/// 94% and 88%. Swipe the front card sideways (it follows the finger and tilts) to
/// bring the next forward, wrapping round; tap it to open. Any number of cards:
/// those further back wait hidden behind the third. Dots under it show which is in
/// front. Lab Reports and Prescriptions ("Latest") and Personal Challenges use it.
struct PeekDeck<Item: Identifiable, Card: View>: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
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
    /// The finger's travel, kept out of this view's body (5 Dec: lag): only each card's pose reads it, so a drag
    /// moves the cards without building their contents again on every frame.
    @State private var motion = DeckMotion()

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
                // As the front card is dragged the cards behind come forward with it (5 Dec: seamless), each
                // moving toward the place in front of it, and the next hidden one fades in at the back. Only the
                // cards that can show are built: the front, the two behind and the one waiting (5 Dec: lag).
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let depth = (index - current + count) % max(count, 1)
                    if depth <= layers {
                        card(item, index + 1, count)
                            .modifier(DeckPose(motion: motion, depth: depth, count: count, layers: layers, peek: peek))
                            .zIndex(Double(count - depth))
                            .allowsHitTesting(depth == 0)
                    }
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
                        if motion.sideways == nil { motion.sideways = abs(value.translation.width) > abs(value.translation.height) }
                        if motion.sideways == true { motion.drag = value.translation.width }
                    }
                    .onEnded { value in
                        let moved = value.translation.width + value.predictedEndTranslation.width * 0.2
                        let wasSideways = motion.sideways == true
                        motion.sideways = nil
                        if wasSideways, abs(moved) > 90, count > 1 {
                            withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.25)) {
                                front = (current + (moved < 0 ? 1 : count - 1)) % count
                                motion.drag = 0
                            }
                        } else {
                            withAnimation(.spring(duration: 0.35, bounce: 0.3)) { motion.drag = 0 }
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
                                    .fill(index == current ? (photoTheme?.cream ?? tint(items[current])) : (photoTheme.map { $0.cream.opacity(0.25) } ?? Theme.Metric.track))
                                    .frame(width: index == current ? 18 : 6, height: 6)
                            }
                        }
                    } else {
                        Text("\(current + 1) of \(count)")
                            .font(Typography.caption)
                            .monospacedDigit()
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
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

/// The deck's drag, observed only by the cards' poses.
@Observable @MainActor
final class DeckMotion {
    var drag: CGFloat = 0
    /// The drag's direction, settled by its first move: sideways moves the deck, up and down scrolls the page.
    @ObservationIgnored var sideways: Bool?
}

/// Where a card of the deck sits for its depth and the drag: the front one follows the finger and tilts, those
/// behind come forward as it goes. Reading the drag here keeps the card's own content still while it moves.
private struct DeckPose: ViewModifier {
    let motion: DeckMotion
    let depth: Int
    let count: Int
    let layers: Int
    let peek: CGFloat

    func body(content: Content) -> some View {
        let drag = motion.drag
        let progress = count > 1 ? min(1, abs(drag) / 160) : 0
        let rest = CGFloat(min(depth, layers - 1))
        let shown = depth == 0 ? 0 : max(0, rest - (depth < layers ? progress : 0))
        content
            // Drawn as one layer, so moving it is a move of a picture.
            .compositingGroup()
            .scaleEffect(1 - shown * 0.06, anchor: .top)
            .offset(y: -shown * peek)
            .offset(x: depth == 0 ? drag : 0)
            .rotationEffect(.degrees(depth == 0 ? Double(drag / 24) : 0), anchor: .bottom)
            .brightness(-Double(shown) * 0.03)
            .opacity(depth < layers ? 1 : Double(progress))
    }
}
