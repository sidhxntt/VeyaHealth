import SwiftUI

// Construct Design · tabs-glide, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=tabs-glide

/// Filter chips with no bar or card behind them: the words (ink at 70%, icons in their colour) and one
/// drop of ink in the chosen chip's colour. Choose another and the drop's front edge leaves first, its
/// back edge a beat later, so it stretches long and thin, then lands, catches up with itself and wobbles
/// still. The words it passes over turn white exactly where it covers them. A drip sounds, pitched up
/// along the row. Tapping the chosen chip again goes back to the first (All).
/// The app's one kind of single-choice pills: Lab Reports, Prescriptions, the Symptom Registry, Goals,
/// Daily Metrics, History, Women's and Men's Health, the setup forms, Profile and Onboarding. (Pills you
/// can pick several of stay as they are: one drop can only mark one.)
struct GlideChips: View {
    struct Chip: Identifiable {
        let id: String
        let title: String
        var symbol: String? = nil
        var count: Int? = nil
        /// The drop's colour when this chip is chosen, and its icon's.
        let color: Color
        /// Its own typeface (the writing-style picker shows each style in itself).
        var font: Font? = nil
    }

    /// What tapping the chosen chip does.
    enum Again {
        /// Goes back to the first (All).
        case first
        /// Nothing: there's always one chosen.
        case stay
        /// Clears the choice, so none is chosen.
        case clear
    }

    let chips: [Chip]
    @Binding var selection: String
    /// How far the row bleeds past its container: the screen margin on a screen, 0 inside a card.
    let margin: CGFloat
    let again: Again
    /// The words off the drop, and on it.
    let words: Color
    let wordsOnDrop: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// On a photograph: the words in its light, and deep on the drop.
    @Environment(\.photoTheme) private var photoTheme
    private var offWords: Color { photoTheme.map { $0.cream.opacity(0.8) } ?? words }
    private var onWords: Color { photoTheme?.deep ?? wordsOnDrop }
    /// Where each chip sits in the row, for the drop.
    @State private var frames: [String: CGRect] = [:]
    @State private var drop = InkDrop()

    init(
        chips: [Chip],
        selection: Binding<String>,
        margin: CGFloat = ScreenLayout.margin,
        again: Again = .first,
        words: Color = Theme.ink.opacity(0.7),
        wordsOnDrop: Color = .white
    ) {
        self.chips = chips
        _selection = selection
        self.margin = margin
        self.again = again
        self.words = words
        self.wordsOnDrop = wordsOnDrop
    }

    /// Whether anything is chosen: with `.clear`, nothing may be, and the drop goes.
    private var hasChoice: Bool { chips.contains { $0.id == selection } }

    var body: some View {
        ScrollView(.horizontal) {
            ZStack(alignment: .topLeading) {
                inkDrop
                labels(white: false)
                // The same words in white, shown only where the drop is.
                labels(white: true)
                    .opacity(drop.placed && hasChoice ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .mask(alignment: .topLeading) {
                        let height = 38 * (1 - drop.squash)
                        Capsule()
                            .frame(width: drop.width, height: height)
                            .offset(x: drop.left, y: (38 - height) / 2)
                    }
            }
            .coordinateSpace(.named("glideChips"))
            .padding(.horizontal, margin)
            .padding(.vertical, 10)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -margin)
        .padding(.vertical, -10)
        .sensoryFeedback(.selection, trigger: selection)
        .onChange(of: selection) {
            placeDrop(animated: !reduceMotion)
        }
        .onChange(of: frames) {
            // First measured, or the chips changed size (not a new choice): put the drop straight there.
            placeDrop(animated: false)
        }
    }

    private var dropColor: Color { chips.first { $0.id == selection }?.color ?? Theme.ink }

    /// The drop: thinner the more it's stretched past where it's heading.
    private var inkDrop: some View {
        Capsule()
            .fill(dropColor)
            .overlay(
                Capsule().strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.14), .white.opacity(0)], startPoint: .top, endPoint: .center),
                    lineWidth: 1
                )
            )
            .animation(.easeInOut(duration: 0.25), value: dropColor)
            .frame(width: drop.width, height: 38)
            .scaleEffect(x: 1, y: 1 - drop.squash)
            .offset(x: drop.left)
            .opacity(drop.placed && hasChoice ? 1 : 0)
            .animation(.easeOut(duration: 0.2), value: hasChoice)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The chips' words: the real buttons in ink, or (white) the copy the drop reveals.
    private func labels(white: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(Array(chips.enumerated()), id: \.element.id) { index, chip in
                self.chip(chip, index: index, white: white)
            }
        }
    }

    @ViewBuilder
    private func chip(_ chip: Chip, index: Int, white: Bool) -> some View {
        let label = HStack(spacing: 6) {
            if let symbol = chip.symbol {
                Image(systemName: symbol)
                    .font(Typography.caption)
                    .foregroundStyle(white ? onWords : (photoTheme == nil ? chip.color : chip.color.mix(with: .white, by: 0.3)))
            }
            Text(chip.title)
                .font(chip.font ?? Typography.subtext)
                .fixedSize()
            if let count = chip.count {
                // The count beside the name, the same size (as the pills it replaced: "Sleep 1"), a little
                // softer. At caption size it read as a stray mark on the drop, so it looked gone.
                Text("\(count)")
                    .font(Typography.subtext)
                    .monospacedDigit()
                    .fixedSize()
                    .opacity(0.65)
            }
        }
        .foregroundStyle(white ? onWords : offWords)
        .padding(.horizontal, 14)
        .frame(height: 38)

        if white {
            label
        } else {
            let isOn = selection == chip.id
            Button {
                if isOn {
                    switch again {
                    case .stay: return
                    case .first: withAnimation(.snappy) { selection = chips.first?.id ?? chip.id }
                    case .clear: withAnimation(.snappy) { selection = "" }
                    }
                } else {
                    BoardSound.drip(index)
                    withAnimation(.snappy) { selection = chip.id }
                }
            } label: {
                label.contentShape(Capsule())
            }
            .buttonStyle(ChipPressStyle())
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("glideChips")) } action: { frame in
                frames[chip.id] = frame
            }
            .accessibilityLabel(chip.count.map { "\(chip.title), \($0)" } ?? chip.title)
            .accessibilityAddTraits(isOn ? .isSelected : [])
        }
    }

    private func placeDrop(animated: Bool) {
        guard let frame = frames[selection] else { return }
        drop.go(left: frame.minX, right: frame.maxX, animated: animated)
    }
}

// MARK: - Picker

/// `GlideChips` for any list of choices: one drop under the chosen one. The chips are numbered, so any
/// Hashable item works. `chip` gives each one's look (its `id` is ignored).
struct GlidePicker<Item: Hashable>: View {
    let items: [Item]
    let selected: Item?
    var margin: CGFloat = ScreenLayout.margin
    var again: GlideChips.Again = .stay
    var words: Color = Theme.ink.opacity(0.7)
    var wordsOnDrop: Color = .white
    let onSelect: (Item?) -> Void
    let chip: (Item) -> GlideChips.Chip

    init(
        _ items: [Item],
        selected: Item?,
        margin: CGFloat = ScreenLayout.margin,
        again: GlideChips.Again = .stay,
        words: Color = Theme.ink.opacity(0.7),
        wordsOnDrop: Color = .white,
        onSelect: @escaping (Item?) -> Void,
        chip: @escaping (Item) -> GlideChips.Chip
    ) {
        self.items = items
        self.selected = selected
        self.margin = margin
        self.again = again
        self.words = words
        self.wordsOnDrop = wordsOnDrop
        self.onSelect = onSelect
        self.chip = chip
    }

    var body: some View {
        let chips = items.indices.map { i in
            let look = chip(items[i])
            return GlideChips.Chip(id: "\(i)", title: look.title, symbol: look.symbol, count: look.count, color: look.color, font: look.font)
        }
        GlideChips(
            chips: chips,
            selection: Binding(
                get: { selected.flatMap { items.firstIndex(of: $0) }.map { "\($0)" } ?? "" },
                set: { id in onSelect(Int(id).flatMap { $0 >= 0 && $0 < items.count ? items[$0] : nil }) }
            ),
            margin: margin,
            again: again,
            words: words,
            wordsOnDrop: wordsOnDrop
        )
    }
}

/// A plain look for a picker chip: just its words, and the drop's colour.
extension GlideChips.Chip {
    static func plain(_ title: String, color: Color, symbol: String? = nil, font: Font? = nil) -> GlideChips.Chip {
        GlideChips.Chip(id: "", title: title, symbol: symbol, color: color, font: font)
    }
}

// MARK: - Parts

/// A pressed chip shrinks a touch.
private struct ChipPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// The drop under the chosen chip, as two edges on springs. The leading edge is stiff and the
/// trailing one lazy: that's the stretch. Stepped at 60 per second, as the reference is tuned.
@MainActor @Observable
final class InkDrop {
    private(set) var left: CGFloat = 0
    private(set) var right: CGFloat = 0
    /// The width of the chip it's heading for.
    private(set) var aim: CGFloat = 0
    private(set) var placed = false

    @ObservationIgnored private var leftSpeed: CGFloat = 0
    @ObservationIgnored private var rightSpeed: CGFloat = 0
    @ObservationIgnored private var target: (left: CGFloat, right: CGFloat) = (0, 0)
    @ObservationIgnored private var goingRight = true
    @ObservationIgnored private var last: CFTimeInterval?
    private let ticker = FrameTicker()

    var width: CGFloat { max(8, right - left) }

    /// How much thinner it is: it keeps its volume, more or less.
    var squash: CGFloat {
        let stretch = aim > 0 ? max(0, width / aim - 1) : 0
        return min(0.32, stretch * 0.38)
    }

    func go(left newLeft: CGFloat, right newRight: CGFloat, animated: Bool) {
        target = (newLeft, newRight)
        aim = newRight - newLeft
        guard placed, animated else {
            ticker.stop()
            left = newLeft
            right = newRight
            leftSpeed = 0
            rightSpeed = 0
            placed = true
            return
        }
        goingRight = newLeft > left
        last = nil
        ticker.start(fps: 60) { [weak self] link in self?.step(link) }
    }

    private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        let elapsed = now - (last ?? now - 1.0 / 60)
        last = now
        let steps = max(1, min(4, Int((elapsed / (1.0 / 60)).rounded())))
        var l = left, r = right
        for _ in 0..<steps {
            if goingRight {
                rightSpeed = (rightSpeed + (target.right - r) * 0.2) * 0.66
                r += rightSpeed
                leftSpeed = (leftSpeed + (target.left - l) * 0.075) * 0.74
                l += leftSpeed
            } else {
                leftSpeed = (leftSpeed + (target.left - l) * 0.2) * 0.66
                l += leftSpeed
                rightSpeed = (rightSpeed + (target.right - r) * 0.075) * 0.74
                r += rightSpeed
            }
        }
        let still = abs(l - target.left) < 0.15 && abs(r - target.right) < 0.15 && abs(leftSpeed) < 0.05 && abs(rightSpeed) < 0.05
        if still {
            l = target.left
            r = target.right
            leftSpeed = 0
            rightSpeed = 0
            ticker.stop()
        }
        left = l
        right = r
    }
}
