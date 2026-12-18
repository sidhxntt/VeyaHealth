import SwiftUI

/// Which of a board's cards are hidden (7 Dec): their raw values, joined by commas, in `@AppStorage`.
/// A hidden card leaves the board and the rest close up; it comes back only from `BoardCardsSheet`.
enum HiddenCards {
    static let myHealthKey = "myHealth.hiddenCards"
    static let myFitnessKey = "myFitness.hiddenCards"
    /// Profile's switch (7 Dec): only while it's on does the arrow by My Health's and My Fitness's titles show,
    /// so the cards can be shown or hidden. Off by default; what's hidden stays hidden either way.
    static let editingKey = "cards.editing"

    static func decode(_ raw: String) -> Set<String> { Set(raw.split(separator: ",").map(String.init)) }
    static func encode(_ set: Set<String>) -> String { set.sorted().joined(separator: ",") }
}

/// The cards on My Health or My Fitness, each with a switch to show or hide it, opened from the small arrow by
/// the screen's title. A locked card (Overall Health Profile) always shows. See DESIGN.md › My Health.
struct BoardCardsSheet: View {
    struct Card: Identifiable {
        let id: String
        let name: String
        let symbol: String
        var locked = false
    }

    let title: String
    let cards: [Card]
    @Binding var hiddenRaw: String

    @Environment(\.photoTheme) private var photo
    @Environment(\.dismiss) private var dismiss

    private var words: Color { photo?.cream ?? Theme.ink }
    private var soft: Color { photo?.soft ?? Theme.subtle }

    var body: some View {
        let hidden = HiddenCards.decode(hiddenRaw)
        let shown = cards.filter { $0.locked || !hidden.contains($0.id) }.count
        VStack(alignment: .leading, spacing: 0) {
            Text("Cards on \(title)")
                .font(Typography.heading)
                .foregroundStyle(words)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityAddTraits(.isHeader)
            Text("Hide a card to take it off \(title). The others close up, and it waits here until you show it again. \(shown) of \(cards.count) shown.")
                .font(Typography.subtext)
                .foregroundStyle(soft)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
                .contentTransition(.numericText())

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                        if index > 0 {
                            Divider().overlay(words.opacity(0.06)).padding(.leading, 48)
                        }
                        row(card, hidden: hidden)
                    }
                }
                .padding(.horizontal, 14)
                .adaptiveGlass(radius: 24, shadow: false)
                .padding(.top, 20)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)

            // Done at the bottom (7 Dec), under the list: the photograph's light with its deep words.
            AsyncButton(label: "Done", symbol: "checkmark", tone: photo?.cream ?? Theme.ink, ink: photo?.deep ?? .white, stretches: true, instant: true, showsLine: false) {
                dismiss()
            }
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
    }

    @ViewBuilder private func row(_ card: Card, hidden: Set<String>) -> some View {
        let label = HStack(spacing: 12) {
            Image(systemName: card.symbol)
                .font(Typography.caption)
                .foregroundStyle(photo?.deep ?? .white)
                .frame(width: 34, height: 34)
                .background(photo?.tone ?? Theme.ink, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .opacity(card.locked || !hidden.contains(card.id) ? 1 : 0.45)
            VStack(alignment: .leading, spacing: 2) {
                Text(card.name)
                    .font(Typography.subtext)
                    .foregroundStyle(words)
                Text(card.locked ? "Always shown" : hidden.contains(card.id) ? "Hidden" : "Shown")
                    .font(Typography.caption)
                    .foregroundStyle(soft)
                    .contentTransition(.opacity)
            }
        }
        if card.locked {
            HStack {
                label
                Spacer(minLength: 8)
                Image(systemName: "lock.fill")
                    .font(Typography.caption)
                    .foregroundStyle(soft)
            }
            .padding(.vertical, 12)
            .accessibilityElement(children: .combine)
        } else {
            Toggle(isOn: Binding(
                get: { !hidden.contains(card.id) },
                set: { show in
                    var next = HiddenCards.decode(hiddenRaw)
                    if show { next.remove(card.id) } else { next.insert(card.id) }
                    withAnimation(.spring(duration: 0.45, bounce: 0.15)) { hiddenRaw = HiddenCards.encode(next) }
                }
            )) { label }
                .tint(Theme.good)
                .padding(.vertical, 12)
        }
    }
}
