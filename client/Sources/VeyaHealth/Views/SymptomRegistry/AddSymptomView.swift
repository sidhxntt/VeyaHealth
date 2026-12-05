import Inject
import SwiftData
import SwiftUI

/// Add Symptom, in two steps under a progress bar. 1: pick a note from the
/// carousel, a writing style and what it's about. 2: write on the note, with
/// quick-add phrases and a character count. The main button sits at the bottom.
/// With `editing`, it opens on step 2 with that note's choices and saves over it.
/// See DESIGN.md › Symptom Registry.
struct AddSymptomView: View {
    /// The photograph this screen stands on (it sets it for what's inside, so its own words read it from here):
    /// Home's, in Symptom Registry's colour. DESIGN.md › Home › On the photograph.
    private var photoTheme: PhotoTheme? { SymptomRegistryView.photo }
    @Environment(\.accessibilityReduceMotion) private var reduceMotionForGround
    var editing: SymptomNote? = nil
    var onHome: () -> Void = {}
    var onSaved: (SymptomNote) -> Void = { _ in }

    private enum Step { case style, write }

    private static let limit = 240
    private static let quickAdds = ["Started today", "For a few days", "Getting worse", "Getting better", "Comes and goes", "Mild", "Severe", "Worse at night"]

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var step: Step = .style
    @State private var styleID: Int? = 2
    /// Nothing is picked for you: the writing style and what it's about start unpicked, and "Next" waits
    /// for both. (The note itself is a deck, so one card is always in front.)
    @State private var font: NoteFont?
    @State private var category: SymptomCategory?
    /// Until a style is picked, the note shows in the handwritten style (only for the preview).
    private var face: NoteFont { font ?? .handwritten }
    private var ready: Bool { step == .write ? !trimmed.isEmpty : (font != nil && category != nil) }
    @State private var text = ""
    @State private var loaded = false

    private var style: NoteStyle { NoteStyle.style(id: styleID ?? 2) }
    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(onBack: back, onHome: onHome)
            header
                .padding(.horizontal, ScreenLayout.margin)
            Group {
                switch step {
                case .style:
                    styleStep
                        .transition(.move(edge: .leading).combined(with: .opacity))
                case .write:
                    writeStep
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { mainButton }
        .screenEntrance(.zoom)
        .photoGround(SymptomRegistryView.photo, still: reduceMotionForGround, inner: true)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { loadEditing() }
        .enableInjection()
    }

    private func loadEditing() {
        guard let editing, !loaded else { return }
        loaded = true
        styleID = editing.styleID
        font = editing.font
        category = editing.category
        text = editing.text
        step = .write
    }

    // MARK: Header

    /// Step eyebrow, the heading, and a two-part progress bar.
    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow(step == .style ? "Step 1 of 2 · Pick a note" : "Step 2 of 2 · Write it down", color: (photoTheme?.tone ?? Sky.symptoms.eyebrow))
                .contentTransition(.opacity)
            Text(editing == nil ? "Add Symptom" : "Edit Symptom")
                .font(Typography.heading)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 6) {
                Capsule().fill((photoTheme?.tone ?? Sky.symptoms.eyebrow))
                Capsule().fill(step == .write ? (photoTheme?.tone ?? Sky.symptoms.eyebrow) : (photoTheme?.cream ?? Theme.ink).opacity(0.1))
            }
            .frame(height: 5)
            .padding(.top, 8)
            .animation(.snappy, value: step)
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Step 1

    private var styleStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                sectionHeader("Pick a note", trailing: style.name)
                    .padding(.top, 20)

                NoteStylePicker(styleID: $styleID, font: face)
                    .padding(.horizontal, -ScreenLayout.margin)
                    .padding(.top, 6)

                sectionHeader("Writing style", trailing: nil)
                    .padding(.top, 24)
                // The ink-drop chips (`GlidePicker`), each style written in itself.
                GlidePicker(NoteFont.allCases, selected: font) { option in
                    if let option { font = option }
                } chip: { option in
                    .plain(option.title, color: (photoTheme?.cream ?? Theme.ink), font: option.font(size: 17))
                }
                .padding(.top, 10)

                sectionHeader("What's it about?", trailing: nil)
                    .padding(.top, 24)
                // The ink-drop chips (`GlidePicker`), the drop in the category's colour.
                GlidePicker(SymptomCategory.choices, selected: category) { option in
                    if let option { category = option }
                } chip: { option in
                    .plain(option.title, color: photoTheme == nil ? option.color : option.color.mix(with: .white, by: 0.25), symbol: option.symbol)
                }
                .padding(.top, 10)
            }
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: Step 2

    private var writeStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // What was picked in step 1, with a way back.
                HStack(spacing: 8) {
                    SymptomTag(category: category ?? .general)
                    Text("\(style.name) · \(face.title)")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button("Change") { withAnimation(.snappy) { step = .style } }
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.tone ?? Sky.symptoms.eyebrow))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .adaptiveGlass(radius: 20, shadow: false)
                .padding(.top, 18)

                NoteEditorCanvas(style: style, font: face, text: $text, limit: Self.limit)
                    .frame(maxWidth: 330)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 14)

                HStack {
                    Text("Write it the way you'd tell a doctor.")
                    Spacer()
                    Text("\(text.count)/\(Self.limit)")
                        .monospacedDigit()
                }
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .padding(.top, 8)

                sectionHeader("Quick add", trailing: nil)
                    .padding(.top, 20)
                FlowLayout(spacing: 8) {
                    ForEach(Self.quickAdds, id: \.self) { phrase in
                        Button { add(phrase) } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "plus")
                                    .font(Typography.caption)
                                Text(phrase)
                                    .font(Typography.subtext)
                            }
                            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .background(photoTheme.map { $0.cream.opacity(0.1) } ?? Theme.surface, in: Capsule())
                        }
                        .buttonStyle(CardButtonStyle())
                    }
                }
                .padding(.top, 10)
            }
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    private func sectionHeader(_ title: String, trailing: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(Typography.button)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
        }
    }

    /// Appends a phrase as its own short sentence.
    private func add(_ phrase: String) {
        let current = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let joined: String
        if current.isEmpty {
            joined = phrase + "."
        } else {
            let ends = current.hasSuffix(".") || current.hasSuffix("!") || current.hasSuffix("?")
            joined = current + (ends ? " " : ". ") + phrase + "."
        }
        withAnimation(.snappy) { text = String(joined.prefix(Self.limit)) }
    }

    // MARK: Main button

    /// The async button (Construct Design): "Next: write it" on the first step; on the second, "Save note"
    /// folds into a spinning ring and opens to a green "Saved" (or shakes red into "Retry" with the reason).
    private var mainButton: some View {
        AsyncButton(
            label: step == .style ? "Next: write it" : (editing == nil ? "Save note" : "Save changes"),
            symbol: step == .style ? "arrow.right" : "checkmark",
            tone: photoTheme?.cream ?? .black,
            ink: photoTheme?.deep ?? .white,
            savingLine: "Saving your note…",
            savedLine: editing == nil ? "Note saved" : "Changes saved",
            instant: step == .style,
            action: { try next() },
            onSaved: finish
        )
        .opacity(ready ? 1 : 0.4)
        .missingInput(ready ? nil : (step == .write ? "Write what you're feeling." : (font == nil ? "Pick a handwriting." : "Pick a category.")))
        .frame(maxWidth: .infinity)
        .padding(.horizontal, ScreenLayout.margin)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    // MARK: Actions

    private func back() {
        if step == .write && editing == nil {
            withAnimation(.snappy) { step = .style }
        } else {
            dismiss()
        }
    }

    /// The saved note, handed on once "Saved" has been seen.
    @State private var saved: SymptomNote?

    private func next() throws {
        switch step {
        case .style:
            guard ready else { return }
            withAnimation(.snappy) { step = .write }
        case .write:
            guard !trimmed.isEmpty else { return }
            if let editing {
                if editing.text != trimmed { editing.careResponse = nil }
                editing.text = trimmed
                editing.styleID = style.id
                editing.fontID = face.rawValue
                editing.categoryID = (category ?? .general).rawValue
                try context.save()
                saved = editing
                return
            }
            let note = SymptomNote(text: trimmed, styleID: style.id, font: face, category: category ?? .general)
            context.insert(note)
            do {
                try context.save()
            } catch {
                context.delete(note)
                throw SaveFailure()
            }
            saved = note
        }
    }

    private func finish() {
        if let saved { onSaved(saved) }
    }

    private struct SaveFailure: LocalizedError {
        var errorDescription: String? { "Couldn't save the note. What you wrote is still here." }
    }
}

#Preview {
    AddSymptomView()
        .modelContainer(for: SymptomNote.self, inMemory: true)
}
