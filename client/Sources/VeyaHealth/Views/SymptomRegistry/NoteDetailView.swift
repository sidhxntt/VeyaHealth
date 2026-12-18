import Inject
import SwiftData
import SwiftUI

/// One note (Daylight): when it was written in big numerals, the note floating on
/// glass, three pieces of context (sleep the night before, similar notes, your
/// temperature), the way into the Care+ chat, and Edit / Share / Delete.
/// See DESIGN.md › Symptom note.
struct NoteDetailView: View {
    /// The photograph this screen stands on (it sets it for what's inside, so its own words read it from here):
    /// Home's, in Symptom Registry's colour. DESIGN.md › Home › On the photograph.
    private var photoTheme: PhotoTheme? { SymptomRegistryView.photo }
    @Environment(\.accessibilityReduceMotion) private var reduceMotionForGround
    let note: SymptomNote
    var onHome: () -> Void = {}
    var onEdit: () -> Void = {}
    /// Called after the note is deleted, to leave the screen.
    var onDeleted: () -> Void = {}

    /// Opens the Care+ chat about this note.
    var onChat: () -> Void = {}

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @State private var editingTemperature = false
    @State private var confirmingDelete = false
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 0) {
            // Back, the eyebrow, and the score avatar top-right.
            ZStack {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "arrow.left")
                            .font(Typography.button)
                            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                            .frame(width: 44, height: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back")
                    Spacer()
                    ScoreAvatar()
                }
                .padding(.horizontal, 24)
                Eyebrow("Symptom note", color: (photoTheme?.tone ?? Sky.symptoms.eyebrow))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    heading
                        .reveal(appeared, delay: 0.02)

                    NoteCanvas(style: note.style, font: note.font, text: note.text)
                        .frame(maxWidth: 300)
                        .contextMenu {
                            Button(action: onEdit) { Label("Edit note", systemImage: "square.and.pencil") }
                            Button(role: .destructive) { confirmingDelete = true } label: { Label("Delete note", systemImage: "trash") }
                        }
                        .bobbing(4, duration: 2.4)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 18)
                        .padding(.bottom, 22)
                        .padding(.horizontal, 8)
                        // Straight on the sky, no card behind it; the paper keeps its own shadow.
                        .shadow(color: (photoTheme?.deep ?? Theme.ink).opacity(0.14), radius: 14, y: 10)
                        .padding(.top, 16)
                        .reveal(appeared, delay: 0.08)

                    contextTiles
                        .padding(.top, 12)
                        .reveal(appeared, delay: 0.14)

                    care
                        .padding(.top, 16)
                        .reveal(appeared, delay: 0.2)

                    actions
                        .padding(.top, 12)
                        .reveal(appeared, delay: 0.26)
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .screenEntrance(.none)
        .photoGround(SymptomRegistryView.photo, still: reduceMotionForGround, inner: true)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $editingTemperature) {
            TemperatureSheet(note: note)
                .presentationDetents([.height(380)])
                .presentationCornerRadius(32)
                .photoSheet(photoTheme)
        }
        .confirmationDialog("Delete this note?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete note", role: .destructive, action: delete)
        } message: {
            Text("It's removed from your registry and your health profile.")
        }
        .onAppear { withAnimation { appeared = true } }
        .enableInjection()
    }

    // MARK: Heading

    private var heading: some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow(
                CycleCache.dated("\(note.createdAt.formatted(.dateTime.weekday(.wide))) · \(NoteDates.day(note.createdAt))", note.createdAt),
                color: (photoTheme?.tone ?? Sky.symptoms.eyebrow)
            )
            Text(NoteDates.time(note.createdAt))
                .font(Typography.numeral(52))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 6) {
                SymptomTag(category: note.category)
                Text(note.font.title)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(photoTheme.map { $0.cream.opacity(0.12) } ?? .white.opacity(0.8), in: Capsule())
            }
        }
        .padding(.top, 10)
    }

    // MARK: Context

    private var contextTiles: some View {
        let calendar = Day.calendar
        let day = calendar.startOfDay(for: note.createdAt)
        let sleep = SampleDaily.values(for: day).sleep
        let usual = HealthProfileEngine.average((1...28).compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: day).map { SampleDaily.values(for: $0).sleep }
        })
        let delta = Int(((sleep - usual) * 60).rounded())
        let similar = notes.filter {
            $0.category == note.category && calendar.isDate($0.createdAt, equalTo: note.createdAt, toGranularity: .month)
        }.count

        return HStack(alignment: .top, spacing: 8) {
            // Only this person's own sleep: the demo's sample night isn't a fact about the day they felt unwell
            // (18 Dec: "7h · About your average" from samples).
            contextTile(
                "Sleep the night before",
                value: SampleDaily.isReal && sleep > 0 ? formatDuration(minutes: Int((sleep * 60).rounded())) : "–",
                line: !SampleDaily.isReal ? "Connect Apple Health" : (sleep <= 0 ? "Not recorded" : (abs(delta) < 10 ? "About your average" : "\(formatDuration(minutes: abs(delta))) \(delta < 0 ? "under" : "over") your average"))
            )
            contextTile("Similar notes", value: "\(similar)", line: "\(note.category.title) this month")
            Button { editingTemperature = true } label: {
                contextTile(
                    "Temperature",
                    value: note.temperature.map { String(format: "%.1f°", $0) } ?? "Add",
                    line: temperatureLine,
                    valueColor: (note.temperature ?? 0) >= 38 ? Color(hex: 0xB4421F) : (note.temperature == nil ? (photoTheme?.tone ?? Sky.symptoms.eyebrow) : (photoTheme?.cream ?? Theme.ink))
                )
            }
            .buttonStyle(CardButtonStyle())
            .accessibilityHint("Log your temperature")
        }
    }

    private var temperatureLine: String {
        guard let value = note.temperature else { return "Not logged yet" }
        switch value {
        case 39...: return "Fever · tap to change"
        case 38..<39: return "Mild fever · tap to change"
        default: return "Tap to change"
        }
    }

    private func contextTile(_ label: String, value: String, line: String, valueColor: Color? = nil) -> some View {
        let valueColor = valueColor ?? (photoTheme?.cream ?? Theme.ink)
        return VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
            Text(value)
                .font(Typography.numeral(22))
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(line)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .adaptiveGlass(radius: 22)
        .accessibilityElement(children: .combine)
    }

    // MARK: Care+

    /// Before a chat: the purple "Ask Care+" card. After one: Care+'s last answer
    /// on glass, with a way back into the chat.
    @ViewBuilder private var care: some View {
        if let response = note.careResponse {
            Button(action: onChat) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "sparkles")
                            .font(Typography.subtext)
                            .foregroundStyle(photoTheme?.deep ?? .white)
                            .frame(width: 34, height: 34)
                            .background(photoTheme?.tone ?? Theme.Card.myHealth, in: Circle())
                        Text("Care+ said")
                            .font(Typography.subtext)
                            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        Spacer()
                        Text("Not a diagnosis")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                    Text(response)
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 4) {
                        Text("Continue the chat")
                        Image(systemName: "arrow.right")
                    }
                    .font(Typography.caption)
                    .foregroundStyle(photoTheme?.tone ?? Sky.myHealth.eyebrow)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .adaptiveGlass(radius: 24)
            }
            .buttonStyle(CardButtonStyle())
        } else {
            Button(action: onChat) {
                HStack(spacing: 14) {
                    Image(systemName: "sparkles")
                        .font(Typography.cardTitle)
                        .frame(width: 48, height: 48)
                        .background(.white.opacity(0.22), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Ask Care+")
                            .font(Typography.button)
                        Text("What it might be, what helps, when to see a doctor")
                            .font(Typography.caption)
                            .opacity(0.9)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .font(Typography.button)
                }
                // On the photograph: its smoked glass with words in its light (no purple block).
                .foregroundStyle(photoTheme?.cream ?? .white)
                .padding(18)
                .photoGlass(radius: 28)
            }
            .buttonStyle(CardButtonStyle())
        }
    }

    // MARK: Actions

    /// Edit, Share with doctor (the note, date, category and temperature as
    /// text) and Delete, as three glass tiles.
    private var actions: some View {
        HStack(spacing: 8) {
            Button(action: onEdit) {
                actionTile("Edit", systemImage: "square.and.pencil", color: (photoTheme?.cream ?? Theme.ink))
            }
            ShareLink(item: shareText, subject: Text("Symptom note")) {
                actionTile("Share", systemImage: "square.and.arrow.up", color: (photoTheme?.cream ?? Theme.ink))
            }
            Button { confirmingDelete = true } label: {
                actionTile("Delete", systemImage: "trash", color: Color(hex: 0xB4421F))
            }
        }
        .buttonStyle(CardButtonStyle())
    }

    private func actionTile(_ title: String, systemImage: String, color: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(Typography.button)
            Text(title)
                .font(Typography.caption)
        }
        .foregroundStyle(color)
        .frame(maxWidth: .infinity)
        .frame(height: 68)
        .adaptiveGlass(radius: 20, shadow: false)
    }

    private var shareText: String {
        var lines = [
            "Symptom note · \(NoteDates.day(note.createdAt)), \(NoteDates.time(note.createdAt))",
            "Category: \(note.category.title)",
            "",
            note.text,
        ]
        if let temperature = note.temperature {
            lines.insert("Temperature: \(String(format: "%.1f", temperature)) °C", at: 2)
        }
        return lines.joined(separator: "\n")
    }

    /// Leaves first, then deletes once the screen is gone, so nothing reads the
    /// deleted note mid-transition.
    private func delete() {
        let note = note
        let context = context
        onDeleted()
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            context.delete(note)
            try? context.save()
        }
    }
}

/// Logs a temperature with the note: a wheel from 35.0 to 41.0 °C.
private struct TemperatureSheet: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let note: SymptomNote

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var tenths = 370

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your temperature")
                .font(Typography.cardTitle)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            Picker("Temperature", selection: $tenths) {
                ForEach(350...410, id: \.self) { value in
                    Text(String(format: "%.1f °C", Double(value) / 10)).tag(value)
                }
            }
            .pickerStyle(.wheel)
            .frame(height: 150)
            HStack(spacing: 10) {
                if note.temperature != nil {
                    AsyncButton(
                        label: "Clear",
                        tone: photoTheme.map { $0.cream.opacity(0.12) } ?? Theme.solid,
                        ink: (photoTheme?.cream ?? Theme.ink),
                        stretches: true,
                        savedLabel: "Cleared",
                        showsLine: false,
                        action: {
                            note.temperature = nil
                            try context.save()
                        },
                        onSaved: { dismiss() }
                    )
                }
                AsyncButton(
                    label: "Save",
                    symbol: "checkmark",
                    tone: (photoTheme?.cream ?? Theme.ink),
                    ink: photoTheme?.deep ?? .white,
                    stretches: true,
                    showsLine: false,
                    action: {
                        note.temperature = Double(tenths) / 10
                        try context.save()
                    },
                    onSaved: { dismiss() }
                )
            }
        }
        .padding(28)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(photoTheme == nil ? Theme.background : Color.clear)
        .onAppear {
            if let temperature = note.temperature { tenths = Int((temperature * 10).rounded()) }
        }
    }
}
