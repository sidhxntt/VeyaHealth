import SwiftUI

/// Floating glass bar at the bottom of the Prescriptions and Lab Reports screens:
/// Records, a plain black round button raised in the middle (Upload, Scan or Save), Trends.
struct DocumentsBar: View {
    enum Item { case records, trends, none }

    var selected: Item
    var centerSymbol = "plus"
    var centerLabel = "Upload"
    let onRecords: () -> Void
    let onUpload: () -> Void
    let onTrends: () -> Void
    /// On a photograph: its smoked glass, words in its light, the round button in the section's colour.
    @Environment(\.photoTheme) private var photo

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            item("Records", symbol: "doc.on.doc.fill", isSelected: selected == .records, action: onRecords)

            // A plain black round button (5 Dec, was the glass orb), raised out of the bar, with its label under it.
            VStack(spacing: 6) {
                Button(action: onUpload) {
                    Image(systemName: centerSymbol)
                        .font(Typography.button)
                        .foregroundStyle(photo?.deep ?? .white)
                        .frame(width: 58, height: 58)
                        .background(photo?.tone ?? Theme.ink, in: Circle())
                        .shadow(color: (photo?.deep ?? Theme.ink).opacity(photo == nil ? 0.18 : 0.4), radius: 10, y: 6)
                }
                .buttonStyle(CardButtonStyle())
                .accessibilityLabel(centerLabel)
                .sensoryFeedback(.impact(weight: .light), trigger: tapped)
                .simultaneousGesture(TapGesture().onEnded { tapped += 1 })
                .padding(.top, -36)
                Button(action: onUpload) {
                    Text(centerLabel)
                        .font(Typography.caption)
                        .foregroundStyle(photo?.cream ?? Theme.ink)
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)

            item("Trends", symbol: "chart.bar.xaxis", isSelected: selected == .trends, action: onTrends)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .frame(height: 64)
        .background {
            if let photo {
                Color.clear.photoGlassCapsule(photo)
            } else {
                Capsule()
                    .fill(.white.opacity(0.55))
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.75), lineWidth: 1))
                    .shadow(color: Theme.ink.opacity(0.16), radius: 20, y: 14)
            }
        }
        .padding(.horizontal, 48)
        .sensoryFeedback(.selection, trigger: selected == .trends)
    }

    @State private var tapped = 0

    private func item(_ title: String, symbol: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(Typography.subtext)
                    .frame(height: 22)
                Text(title)
                    .font(Typography.caption)
            }
            .foregroundStyle((photo?.cream ?? Theme.ink).opacity(isSelected ? 1 : 0.45))
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
