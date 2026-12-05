import SwiftUI

/// One option in `SubTabs`.
struct SubTab<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    /// Shown faint after the title; nil for none.
    var count: Int?
    var id: Value { value }
}

/// Subtabs inside a screen: a white capsule with the options in equal widths and
/// an ink pill that slides to the chosen one (counts faint after the titles),
/// with a selection haptic. Use it instead of stacking sections down a long
/// page: Lab Reports and Prescriptions Trends, Health Profile connections.
/// See DESIGN.md › Subtabs.
struct SubTabs<Value: Hashable>: View {
    @Binding var selection: Value
    let tabs: [SubTab<Value>]

    @Namespace private var pill
    /// On a photograph: a faint capsule of its light, the pill in its light with deep words.
    @Environment(\.photoTheme) private var photo

    var body: some View {
        HStack(spacing: 4) {
            ForEach(tabs) { tab in
                let selected = selection == tab.value
                Button {
                    withAnimation(.snappy(duration: 0.3)) { selection = tab.value }
                } label: {
                    HStack(spacing: 4) {
                        Text(tab.title)
                        if let count = tab.count {
                            Text("\(count)")
                                .foregroundStyle(selected ? (photo?.deep ?? Color.white).opacity(0.6) : (photo?.soft ?? Theme.subtle))
                        }
                    }
                    .font(Typography.caption)
                    .foregroundStyle(selected ? (photo?.deep ?? Color.white) : (photo?.cream ?? Theme.ink))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background {
                        if selected {
                            Capsule().fill(photo?.cream ?? Theme.ink).matchedGeometryEffect(id: "pill", in: pill)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.count.map { "\(tab.title), \($0)" } ?? tab.title)
                .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(4)
        .background {
            if let photo {
                Capsule()
                    .fill(photo.cream.opacity(0.1))
                    .overlay(Capsule().strokeBorder(photo.cream.opacity(0.14), lineWidth: 1))
            } else {
                Capsule().fill(.white.opacity(0.6))
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}
