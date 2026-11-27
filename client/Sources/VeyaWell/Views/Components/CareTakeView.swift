import SwiftUI

/// Care+'s short take on an insight, on a soft purple panel: the sparkles mark,
/// "Care+", and "Ask Care+ ›" (opens the chat with the topic pinned), then the
/// take. Shows the written-in-advance text until the on-device one is ready,
/// then fades to it. `onColor` is for gradient or ink cards.
/// See DESIGN.md › Care+ everywhere.
struct CareTakeView: View {
    let topic: CareTopic
    var onColor = false

    @Environment(\.openCare) private var openCare

    var body: some View {
        let takes = CareTakes.shared
        let written = takes.text(for: topic)
        let accent: Color = onColor ? .white : Sky.myHealth.eyebrow

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                Text("Care+")
                if takes.isWriting(topic) {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(accent)
                        .accessibilityLabel("Care+ is writing")
                }
                Spacer(minLength: 8)
                Button { openCare(topic) } label: {
                    HStack(spacing: 3) {
                        Text("Ask Care+")
                        Image(systemName: "chevron.right")
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens a Care+ chat about this")
            }
            .font(Typography.caption)
            .fontWeight(.semibold)
            .foregroundStyle(accent)

            Text(written ?? topic.take)
                .font(Typography.subtext)
                .fontWeight(.medium)
                .foregroundStyle(onColor ? Color.white : Theme.ink)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
                .animation(.easeInOut(duration: 0.35), value: written)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(onColor ? Color.white.opacity(0.16) : Theme.Metric.purple.opacity(0.09), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .task(id: CareTakes.key(for: topic)) { takes.request(topic) }
    }
}
