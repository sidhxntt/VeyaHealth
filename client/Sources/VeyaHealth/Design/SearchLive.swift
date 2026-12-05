import SwiftUI
import UIKit

// Construct Design · search-live, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=search-live

/// A search with no box and no dropdown: the answer is the type itself. You type, and the best
/// match swells to headline size while the runners-up shrink and fade beneath it; the letters you
/// typed are inked inside every result. Each keystroke re-ranks the list and the lines spring to
/// their new places and sizes. Tap a line to open it. Nothing found: the magnifier shakes its head.
/// The field binds to `text`, so the screen can keep filtering its own list as well.
/// Reduce Motion: lines change size and place at once, no shake.
struct SearchLive: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    struct Item: Identifiable, Equatable {
        let id: String
        let title: String
        /// Shown beside the big line.
        let meta: String
        /// Other words that count as a match (a summary, the read text), without inking.
        var alsoMatches: String = ""
    }

    @Binding var text: String
    let placeholder: String
    let items: [Item]
    /// The matched letters, the caret, the focus line and the opened key.
    var tone: Color = Theme.ink
    let onOpen: (Item) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    @State private var shake = 0
    @State private var opened: String?

    private static let maxLines = 4
    private static let line: CGFloat = 44
    private static let sizes: [CGFloat] = [1, 0.68, 0.54, 0.46]
    private static let fades: [Double] = [1, 0.7, 0.5, 0.36]
    private static let dim = Color(hex: 0xA9A9A6)
    /// The greys, or the photograph's light at the same weights.
    private var dim: Color { photoTheme.map { $0.cream.opacity(0.42) } ?? Self.dim }
    private func grey(_ hex: UInt32, _ light: Double) -> Color { photoTheme.map { $0.cream.opacity(light) } ?? Color(hex: hex) }
    /// The list keeps one height while you type (four lines at their sizes), so nothing under it moves.
    private static var listHeight: CGFloat { sizes.reduce(0) { $0 + line * $1 } + 2 * CGFloat(sizes.count - 1) }
    private static var spring: Animation { .timingCurve(0.3, 1.4, 0.45, 1, duration: 0.56) }

    private struct Ranked: Identifiable {
        let item: Item
        let hits: Set<Int>
        var id: String { item.id }
    }

    var body: some View {
        let query = text.trimmingCharacters(in: .whitespaces)
        let ranked = rank(query)
        let none = !query.isEmpty && ranked.isEmpty
        VStack(alignment: .leading, spacing: 16) {
            field(has: !query.isEmpty, none: none)
            if !query.isEmpty {
                results(ranked, none: none, query: query)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86), value: query.isEmpty)
        .onChange(of: ranked.first?.id) { _, top in
            if top != nil, !query.isEmpty { BoardSound.play(.searchTop) }
        }
        .onChange(of: none) { _, nothing in
            guard nothing else { return }
            shake += 1
            BoardSound.play(.searchNone)
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
    }

    // MARK: The field: a line of big type on a rule, no box

    private func field(has: Bool, none: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(Typography.button)
                .foregroundStyle(has || focused ? (photoTheme?.cream ?? Theme.ink) : dim)
                .animation(.easeInOut(duration: 0.2), value: has || focused)
                .keyframeAnimator(initialValue: 0.0, trigger: shake) { content, angle in
                    content.rotationEffect(.degrees(reduceMotion ? 0 : angle), anchor: UnitPoint(x: 0.45, y: 0.45))
                } keyframes: { _ in
                    KeyframeTrack {
                        CubicKeyframe(-16, duration: 0.084)
                        CubicKeyframe(13, duration: 0.105)
                        CubicKeyframe(-8, duration: 0.105)
                        CubicKeyframe(4, duration: 0.076)
                        CubicKeyframe(0, duration: 0.05)
                    }
                }
                .accessibilityHidden(true)

            // Nothing in the search is bold: the placeholder, what you type and the results.
            TextField(text: $text, prompt: Text(placeholder).foregroundStyle(grey(0xBCBCB9, 0.38))) {
                Text(placeholder)
            }
            .font(Typography.cardTitle)
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .tint(tone)
            .focused($focused)
            .submitLabel(.search)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .onSubmit {
                if let first = rank(text.trimmingCharacters(in: .whitespaces)).first { open(first.item) }
            }

            Button {
                text = ""
                focused = true
            } label: {
                Image(systemName: "xmark")
                    .font(Typography.eyebrow)
                    .foregroundStyle(grey(0x5D5D5B, 0.8))
                    .frame(width: 22, height: 22)
                    .background((photoTheme?.cream ?? Theme.ink).opacity(0.08), in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .opacity(text.isEmpty ? 0 : 1)
            .scaleEffect(text.isEmpty ? 0.4 : 1)
            .animation(
                text.isEmpty ? .easeIn(duration: 0.16) : (reduceMotion ? nil : .timingCurve(0.3, 1.4, 0.45, 1, duration: 0.38)),
                value: text.isEmpty
            )
            .allowsHitTesting(!text.isEmpty)
            .accessibilityHidden(text.isEmpty)
            .accessibilityLabel("Clear search")
            .padding(.trailing, -11)
        }
        .frame(height: 52)
        .overlay(alignment: .bottom) { rule(on: focused || has) }
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
    }

    /// A faint rule that fills with the tone from the left while you're searching.
    private func rule(on: Bool) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill((photoTheme?.cream ?? Theme.ink).opacity(0.12))
            Capsule()
                .fill(tone)
                .scaleEffect(x: on ? 1 : 0, y: 1, anchor: .leading)
                .animation(
                    on ? (reduceMotion ? nil : Self.spring) : .timingCurve(0.4, 0, 0.2, 1, duration: 0.26),
                    value: on
                )
        }
        .frame(height: 1.5)
        .allowsHitTesting(false)
    }

    // MARK: The results: rank decides place, size and ink

    private func results(_ ranked: [Ranked], none: Bool, query: String) -> some View {
        var places: [String: (y: CGFloat, size: CGFloat, fade: Double, index: Int)] = [:]
        var y: CGFloat = 0
        for (index, entry) in ranked.enumerated() {
            let distance = min(index, Self.sizes.count - 1)
            places[entry.id] = (y, Self.sizes[distance], Self.fades[distance], index)
            y += Self.line * Self.sizes[distance] + 2
        }
        // The lines live in an overlay, so however wide the big one is it never widens the page.
        return Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: Self.listHeight)
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                ForEach(ranked) { entry in
                    let place = places[entry.id] ?? (0, 1, 1, 0)
                    row(entry, big: place.index == 0)
                        .scaleEffect(place.size, anchor: .topLeading)
                        .offset(y: place.y)
                        .opacity(place.fade)
                        .animation(reduceMotion ? nil : Self.spring.delay(Double(place.index) * 0.022), value: place.y)
                        .animation(reduceMotion ? nil : Self.spring.delay(Double(place.index) * 0.022), value: place.size)
                        .transition(.opacity.combined(with: .offset(y: 14)))
                }
                Text("Nothing for “\(String(query.prefix(18)))”")
                    .font(Typography.subtext)
                    .foregroundStyle(grey(0x8D8D8A, 0.55))
                    .opacity(none ? 1 : 0)
                    .offset(y: none ? 8 : 16)
                    .animation(none ? (reduceMotion ? nil : Self.spring.delay(0.08)) : .easeOut(duration: 0.16), value: none)
                    .accessibilityHidden(!none)
                }
            }
    }

    private func row(_ entry: Ranked, big: Bool) -> some View {
        let isOpen = opened == entry.id
        return Button {
            open(entry.item)
        } label: {
            // The title, its meta and the key on one line; on a narrow screen the meta, then the key,
            // step aside rather than push past the edge.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    title(entry, big: big, open: isOpen).fixedSize()
                    meta(entry, big: big)
                    keyOnLine(big: big, open: isOpen)
                }
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    title(entry, big: big, open: isOpen).fixedSize()
                    keyOnLine(big: big, open: isOpen)
                }
                title(entry, big: big, open: isOpen)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .frame(height: Self.line, alignment: .leading)
            .keyframeAnimator(initialValue: 1.0, trigger: isOpen) { content, scale in
                content.scaleEffect(reduceMotion ? 1 : scale, anchor: .leading)
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(0.95, duration: 0.18)
                    CubicKeyframe(1, duration: 0.34)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("\(entry.item.title), \(entry.item.meta)"))
        .accessibilityHint(Text("Opens it"))
    }

    private func title(_ entry: Ranked, big: Bool, open: Bool) -> Text {
        Text(inked(entry.item.title, hits: entry.hits, big: big, open: open))
            .font(Typography.cardTitle)
    }

    private func meta(_ entry: Ranked, big: Bool) -> some View {
        Text(entry.item.meta)
            .font(Typography.caption)
            .foregroundStyle(grey(0x8D8D8A, 0.55))
            .fixedSize()
            .opacity(big ? 1 : 0)
            .offset(x: big ? 0 : -6)
            .animation(big ? (reduceMotion ? nil : .timingCurve(0.3, 1.4, 0.45, 1, duration: 0.46).delay(0.09)) : .easeIn(duration: 0.16), value: big)
    }

    private func keyOnLine(big: Bool, open: Bool) -> some View {
        key(open: open)
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            .opacity(big ? 1 : 0)
            .scaleEffect(big ? 1 : 0.4)
            .animation(big ? (reduceMotion ? nil : .timingCurve(0.3, 1.4, 0.45, 1, duration: 0.42).delay(0.14)) : .easeIn(duration: 0.14), value: big)
    }

    /// The return key beside the big line; once opened it fills with the tone and shows a tick.
    private func key(open: Bool) -> some View {
        ZStack {
            Image(systemName: "return")
                .opacity(open ? 0 : 1)
                .scaleEffect(open ? 0.3 : 1)
            Image(systemName: "checkmark")
                .opacity(open ? 1 : 0)
                .scaleEffect(open ? 1 : 0.3)
        }
        .font(Typography.eyebrow)
        .foregroundStyle(open ? (photoTheme?.deep ?? Color.white) : grey(0x5D5D5B, 0.8))
        .frame(width: 22, height: 22)
        .background(open ? tone : (photoTheme?.cream ?? Theme.ink).opacity(0.07), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .animation(reduceMotion ? nil : .timingCurve(0.3, 1.4, 0.45, 1, duration: 0.3), value: open)
        .accessibilityHidden(true)
    }

    /// The title with the typed letters in the tone; the rest dim (a little darker on the big line).
    private func inked(_ title: String, hits: Set<Int>, big: Bool, open: Bool) -> AttributedString {
        let rest = open ? (photoTheme?.cream ?? Theme.ink) : (big ? grey(0x77777A, 0.62) : dim)
        var result = AttributedString()
        for (index, character) in title.enumerated() {
            var piece = AttributedString(String(character))
            piece.foregroundColor = hits.contains(index) ? tone : rest
            result += piece
        }
        return result
    }

    private func open(_ item: Item) {
        guard opened == nil else { return }
        opened = item.id
        BoardSound.play(.searchOpen)
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(380))
            onOpen(item)
            try? await Task.sleep(for: .milliseconds(600))
            opened = nil
        }
    }

    // MARK: Ranking

    private func rank(_ query: String) -> [Ranked] {
        guard !query.isEmpty else { return [] }
        var scored: [(Ranked, Double)] = []
        for item in items {
            if let found = Self.match(item.title, query) {
                scored.append((Ranked(item: item, hits: Set(found.hits)), found.score))
            } else if item.alsoMatches.localizedCaseInsensitiveContains(query) {
                scored.append((Ranked(item: item, hits: []), -100))
            }
        }
        return scored.sorted { $0.1 > $1.1 }.prefix(Self.maxLines).map(\.0)
    }

    /// Loose matching: every typed letter, in order. Runs of letters, starts of words and an early
    /// first hit score higher. Returns the matched positions.
    static func match(_ title: String, _ query: String) -> (score: Double, hits: [Int])? {
        let t = Array(title.lowercased())
        let typed = query.lowercased().trimmingCharacters(in: .whitespaces)
        let s = Array(typed.filter { !$0.isWhitespace })
        guard !s.isEmpty else { return (0, []) }
        if let range = title.lowercased().range(of: typed) {
            let sub = title.lowercased().distance(from: title.lowercased().startIndex, to: range.lowerBound)
            let hits = (sub..<min(t.count, sub + typed.count)).filter { t[$0] != " " }
            let wordStart = sub == 0 || t[sub - 1] == " "
            return (Double(100 - sub + (wordStart ? 30 : 0)), hits)
        }
        var hits: [Int] = []
        var score = 0.0
        var previous = -2
        var j = 0
        for i in t.indices where j < s.count {
            guard t[i] == s[j] else { continue }
            hits.append(i)
            score += i == previous + 1 ? 6 : 1
            if i == 0 || t[i - 1] == " " { score += 4 }
            previous = i
            j += 1
        }
        guard j == s.count, let first = hits.first else { return nil }
        return (score - Double(first) * 0.3, hits)
    }
}
