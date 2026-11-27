import SwiftUI

/// Floating glass bar at the bottom of the Prescriptions and Lab Reports screens:
/// Records, the raised glass orb in the middle (Upload, Scan or Save), Trends.
struct DocumentsBar: View {
    enum Item { case records, trends, none }

    var selected: Item
    var centerSymbol = "plus"
    var centerLabel = "Upload"
    let onRecords: () -> Void
    let onUpload: () -> Void
    let onTrends: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            item("Records", symbol: "doc.on.doc.fill", isSelected: selected == .records, action: onRecords)

            // The glass orb (Construct Design), raised out of the bar, with its label under it.
            VStack(spacing: 6) {
                GlassOrb(glyph: orbGlyph, size: 58, label: centerLabel, shadow: false, action: onUpload)
                    .padding(.top, -36)
                Button(action: onUpload) {
                    Text(centerLabel)
                        .font(Typography.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.ink)
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)
            // Drawn under Records and Trends, so the orb's coloured light falls behind them.
            .zIndex(-1)

            item("Trends", symbol: "chart.bar.xaxis", isSelected: selected == .trends, action: onTrends)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .frame(height: 64)
        .background {
            Capsule()
                .fill(.white.opacity(0.55))
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.75), lineWidth: 1))
                .shadow(color: Theme.ink.opacity(0.16), radius: 20, y: 14)
        }
        .padding(.horizontal, 48)
        .sensoryFeedback(.selection, trigger: selected == .trends)
    }

    /// Upload's plus folds into a tick when pressed; Save shows the tick; anything else keeps its symbol.
    private var orbGlyph: GlassOrb.Glyph {
        switch centerSymbol {
        case "plus": .plus
        case "checkmark": .tick
        default: .symbol(centerSymbol)
        }
    }

    private func item(_ title: String, symbol: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(Typography.subtext)
                    .frame(height: 22)
                Text(title)
                    .font(Typography.caption)
                    .fontWeight(isSelected ? .semibold : .medium)
            }
            .foregroundStyle(Theme.ink.opacity(isSelected ? 1 : 0.45))
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
