import SwiftData
import SwiftUI

// What was read from a document, on its detail screen: how the reading went (couldn't read it, still being read
// on the server, a copy of another, what was left out), the values themselves with a way to correct each one, the
// report's date, and whether it's someone else's.

// MARK: - How the reading went

/// The cards above the values when something needs saying: it couldn't be read (with Try again), the server is
/// still reading it, it's a copy of another document, or part of it wasn't read.
struct DocumentReadingStatus: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let document: MedicalDocument
    let documents: [MedicalDocument]

    private var original: MedicalDocument? {
        guard document.isCopy else { return nil }
        return documents.first { $0.syncID == document.duplicateOf }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !document.readFailure.isEmpty {
                card(symbol: "exclamationmark.triangle.fill", tint: Theme.Metric.orange, title: "Couldn't read this",
                     message: document.readFailure) {
                    AsyncButton(label: "Try again", leadingSymbol: "arrow.clockwise", tone: (photoTheme?.cream ?? Theme.ink), ink: photoTheme?.deep ?? .white, instant: true,
                                showsLine: false, compact: true) {
                        await DocumentProcessor.retry(document)
                    }
                }
            } else if document.awaitingServer {
                card(symbol: "hourglass", tint: (photoTheme?.tone ?? document.kind.sky.eyebrow), title: "Still being read",
                     message: "Veya Health's servers are reading the pages. What they find fills in here, even if you close the app.") {
                    AsyncButton(label: "Check now", leadingSymbol: "arrow.clockwise", tone: (photoTheme?.cream ?? Theme.ink), ink: photoTheme?.deep ?? .white, instant: true,
                                showsLine: false, compact: true) {
                        await SyncEngine.shared.collectReadings()
                    }
                }
            }
            if let original {
                card(symbol: "doc.on.doc", tint: (photoTheme?.soft ?? Theme.subtle), title: "Looks like a copy",
                     message: "Of \(original.displayTitle) from \(NoteDates.day(original.createdAt)). It isn't counted twice in your trends.") {
                    AsyncButton(label: "It's not a copy", leadingSymbol: "checkmark", tone: (photoTheme?.cream ?? Theme.ink), ink: photoTheme?.deep ?? .white, instant: true,
                                showsLine: false, compact: true) {
                        document.countsAnyway = true
                    }
                }
            }
            if !document.readingNote.isEmpty {
                Label(document.readingNote, systemImage: "info.circle")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func card(symbol: String, tint: Color, title: String, message: String,
                      @ViewBuilder action: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol)
                .font(Typography.subtext)
                .foregroundStyle(tint)
            Text(message)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .fixedSize(horizontal: false, vertical: true)
            action()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 22)
    }
}

// MARK: - Values

/// The lab results or the medicine list, each tappable to correct, with a way to add one that was missed.
struct DocumentValuesCard: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let document: MedicalDocument

    @State private var editingResult: ResultDraft?
    @State private var editingItem: ItemDraft?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(document.kind == .labReport ? "Results" : "Medicines", systemImage: document.kind == .labReport ? "testtube.2" : "pills.fill")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.tone ?? document.kind.sky.eyebrow))
            if document.kind == .labReport {
                if document.results.isEmpty {
                    empty("No results were read from this report.")
                }
                ForEach(Array(document.results.enumerated()), id: \.offset) { index, result in
                    Button { editingResult = ResultDraft(result, index: index) } label: { resultRow(result) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Correct it")
                }
                addButton("Add a result") { editingResult = ResultDraft() }
                if !document.findings.isEmpty {
                    findingsList
                }
            } else {
                if document.items.isEmpty {
                    empty("No medicines were read from this prescription.")
                }
                if document.items.contains(where: \.unsure) {
                    checkNote
                }
                ForEach(Array(document.items.enumerated()), id: \.offset) { index, item in
                    Button { editingItem = ItemDraft(item, index: index) } label: { itemRow(item) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Correct it")
                }
                addButton("Add a medicine") { editingItem = ItemDraft() }
            }
            Text("Read wrong? Tap one to correct it. Your corrections are kept if it's read again.")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 24)
        .sheet(item: $editingResult) { draft in
            ResultEditSheet(draft: draft, tint: (photoTheme?.tone ?? document.kind.sky.eyebrow)) { saved in
                var results = document.results
                switch (saved, draft.index) {
                case let (value?, index?): results[index] = value
                case let (value?, nil): results.append(value)
                case let (nil, index?): results.remove(at: index)
                case (nil, nil): break
                }
                document.results = results
                document.valuesEdited = true
            }
            .presentationDetents([.large])
            .photoSheet(photoTheme)
        }
        .sheet(item: $editingItem) { draft in
            ItemEditSheet(draft: draft, tint: (photoTheme?.tone ?? document.kind.sky.eyebrow)) { saved in
                var items = document.items
                switch (saved, draft.index) {
                case let (item?, index?): items[index] = item
                case let (item?, nil): items.append(item)
                case let (nil, index?): items.remove(at: index)
                case (nil, nil): break
                }
                document.items = items
                document.valuesEdited = true
            }
            .presentationDetents([.large])
            .photoSheet(photoTheme)
        }
    }

    private func resultRow(_ result: LabValue) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(result.test)
                    .font(Typography.subtext)
                    .fixedSize(horizontal: false, vertical: true)
                if !result.range.isEmpty {
                    Text("Range \(result.range)")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
            }
            Spacer(minLength: 8)
            Text(result.display)
                .font(Typography.subtext)
                .monospacedDigit()
            if result.flag != .normal {
                pill(result.flag == .high ? "High" : "Low")
            }
            Image(systemName: "chevron.right")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// Results that are words, not numbers (a urine test, a screening test): what was found, and what's expected.
    private var findingsList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Other results")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.tone ?? document.kind.sky.eyebrow))
                .padding(.top, 6)
            ForEach(document.findings) { finding in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(finding.test)
                            .font(Typography.subtext)
                            .fixedSize(horizontal: false, vertical: true)
                        if let expected = finding.expected, !expected.isEmpty {
                            Text("Expected \(expected)")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        }
                    }
                    Spacer(minLength: 8)
                    Text(finding.result)
                        .font(Typography.subtext)
                        .multilineTextAlignment(.trailing)
                    if finding.isUnexpected {
                        pill("Not as expected")
                    }
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// Some of the handwriting couldn't be read with confidence: those medicines say "Check" until they're corrected
    /// or confirmed against the paper.
    private var checkNote: some View {
        let count = document.items.filter(\.unsure).count
        return VStack(alignment: .leading, spacing: 10) {
            Label(count == 1 ? "1 medicine was hard to read" : "\(count) medicines were hard to read", systemImage: "text.magnifyingglass")
                .font(Typography.subtext)
                .foregroundStyle(Theme.Metric.orange)
            Text("Check the marked ones against the paper. Tap one to correct it, or confirm they're right.")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .fixedSize(horizontal: false, vertical: true)
            AsyncButton(label: "They're right", leadingSymbol: "checkmark", tone: (photoTheme?.cream ?? Theme.ink), ink: photoTheme?.deep ?? .white,
                        instant: true, showsLine: false, compact: true) {
                document.items = document.items.map { item in
                    var item = item
                    item.unsure = false
                    item.unclear = ""
                    return item
                }
                // Confirmed by the person: a later reading never marks them again.
                document.valuesEdited = true
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pill(_ text: String) -> some View {
        Text(text)
            .font(Typography.caption)
            .foregroundStyle(Theme.Metric.orange)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Theme.Metric.orange.opacity(0.14), in: Capsule())
            .fixedSize()
    }

    private func itemRow(_ item: PrescribedItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(Typography.subtext)
                    .fixedSize(horizontal: false, vertical: true)
                let detail = [item.dose, item.days.map { "\($0) days" }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                if !detail.isEmpty {
                    Text(detail)
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if item.unsure {
                    Text(item.unclear.isEmpty ? "Hard to read" : "Hard to read: \(item.unclear)")
                        .font(Typography.caption)
                        .foregroundStyle(Theme.Metric.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if item.unsure {
                pill("Check")
            }
            Image(systemName: "chevron.right")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func empty(_ text: String) -> some View {
        Text(text)
            .font(Typography.caption)
            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func addButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: "plus")
                .font(Typography.caption)
                // On a photograph: a cream pill with deep words, as "See in full screen".
                .foregroundStyle(photoTheme?.deep ?? Theme.ink)
                .padding(.horizontal, photoTheme == nil ? 12 : 16)
                .frame(height: photoTheme == nil ? 32 : 40)
                .background(photoTheme?.cream ?? Theme.surface, in: Capsule())
        }
        .buttonStyle(CardButtonStyle())
    }
}

/// A result being corrected or added: text fields, so a half-typed number is fine until Save.
struct ResultDraft: Identifiable {
    let id = UUID()
    var index: Int?
    var test = ""
    var value = ""
    var unit = ""
    var low = ""
    var high = ""

    init() {}

    init(_ result: LabValue, index: Int) {
        self.index = index
        test = result.test
        value = Self.text(result.value)
        unit = result.unit
        low = result.low.map(Self.text) ?? ""
        high = result.high.map(Self.text) ?? ""
    }

    static func text(_ number: Double) -> String { number.formatted(.number.grouping(.never).precision(.fractionLength(0...3))) }

    /// A number as typed, with a comma or a point.
    static func number(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    /// The result, or nil while the test or the value is missing or not a number.
    var result: LabValue? {
        let name = test.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let number = Self.number(value) else { return nil }
        return LabValue(test: name, value: number, unit: unit.trimmingCharacters(in: .whitespaces),
                        low: Self.number(low), high: Self.number(high))
    }
}

struct ItemDraft: Identifiable {
    let id = UUID()
    var index: Int?
    var name = ""
    var dose = ""
    var days = ""

    init() {}

    init(_ item: PrescribedItem, index: Int) {
        self.index = index
        name = item.name
        dose = item.dose
        days = item.days.map(String.init) ?? ""
    }

    /// The medicine as corrected: checked by the person, so no longer marked "Check".
    var item: PrescribedItem? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        return PrescribedItem(name: name, dose: dose.trimmingCharacters(in: .whitespacesAndNewlines),
                              days: Int(days.trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 ? $0 : nil })
    }
}

/// Correct or add one lab result. Save hands back the result; Delete hands back nil.
private struct ResultEditSheet: View {
    @State var draft: ResultDraft
    let tint: Color
    let onSave: (LabValue?) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        EditSheet(title: draft.index == nil ? "Add a result" : "Correct this result", tint: tint, canSave: draft.result != nil,
                  canDelete: draft.index != nil, onSave: { onSave(draft.result); dismiss() }, onDelete: { onSave(nil); dismiss() }) {
            EditField(label: "Test", text: $draft.test, prompt: "HbA1c")
            EditField(label: "Result", text: $draft.value, prompt: "6.4", keyboard: .decimalPad)
            EditField(label: "Unit", text: $draft.unit, prompt: "%")
            HStack(spacing: 10) {
                EditField(label: "Range from", text: $draft.low, prompt: "4.0", keyboard: .decimalPad)
                EditField(label: "Range to", text: $draft.high, prompt: "5.6", keyboard: .decimalPad)
            }
        }
    }
}

/// Correct or add one medicine.
private struct ItemEditSheet: View {
    @State var draft: ItemDraft
    let tint: Color
    let onSave: (PrescribedItem?) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        EditSheet(title: draft.index == nil ? "Add a medicine" : "Correct this medicine", tint: tint, canSave: draft.item != nil,
                  canDelete: draft.index != nil, onSave: { onSave(draft.item); dismiss() }, onDelete: { onSave(nil); dismiss() }) {
            EditField(label: "Medicine and strength", text: $draft.name, prompt: "Metformin 500 mg")
            EditField(label: "How to take it", text: $draft.dose, prompt: "1-0-1 after food")
            EditField(label: "For how many days (empty if ongoing)", text: $draft.days, prompt: "30", keyboard: .numberPad)
        }
    }
}

/// The shared sheet: close, a title, the fields on a glass card, then Save and (for an existing one) Delete.
private struct EditSheet<Fields: View>: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let title: String
    let tint: Color
    let canSave: Bool
    let canDelete: Bool
    let onSave: () -> Void
    let onDelete: () -> Void
    @ViewBuilder let fields: Fields

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(Typography.subtext)
                            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                            .frame(width: 40, height: 40)
                            .background(photoTheme.map { $0.cream.opacity(0.1) } ?? Theme.surface, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                    Spacer()
                }
                Text(title)
                    .font(Typography.cardTitle)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 14) { fields }
                    .padding(16)
                    .adaptiveGlass(radius: 22)
                Button(action: onSave) {
                    Text("Save")
                        .font(Typography.button)
                        .foregroundStyle(photoTheme?.deep ?? .white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background((photoTheme?.cream ?? Theme.ink).opacity(canSave ? 1 : 0.35), in: Capsule())
                }
                .buttonStyle(CardButtonStyle())
                .disabled(!canSave)
                if canDelete {
                    Button(role: .destructive, action: onDelete) {
                        Label("Delete", systemImage: "trash")
                            .font(Typography.subtext)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.Metric.orange)
                }
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .tint(tint)
        .background((photoTheme == nil ? Theme.background : Color.clear).ignoresSafeArea())
    }
}

private struct EditField: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let label: String
    @Binding var text: String
    var prompt: String = ""
    var keyboard: UIKeyboardType = .default

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
            TextField(prompt, text: $text)
                .font(Typography.subtext)
                .keyboardType(keyboard)
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(photoTheme.map { $0.cream.opacity(0.1) } ?? Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

// MARK: - Date and whose it is

/// The report's date (tap to change), with when it was added when that's different.
struct DocumentDateButton: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let document: MedicalDocument
    @State private var editing = false
    @State private var draft = Date.now

    var body: some View {
        Button {
            draft = document.createdAt
            editing = true
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Label(NoteDates.day(document.createdAt), systemImage: "calendar")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                if document.dateSource != .added, let added = document.addedAt,
                   !Day.calendar.isDate(added, inSameDayAs: document.createdAt) {
                    Text("Added \(NoteDates.day(added))")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle).opacity(0.8))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(document.kind.singular) date, \(NoteDates.day(document.createdAt)). Change")
        .sheet(isPresented: $editing) {
            VStack(alignment: .leading, spacing: 16) {
                Text(document.kind == .labReport ? "When was this report done?" : "When was this written?")
                    .font(Typography.cardTitle)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Trends and reports go by this date.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                DatePicker("Date", selection: $draft, in: ...Date.now, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .tint((photoTheme?.tone ?? document.kind.sky.eyebrow))
                Button {
                    document.setDate(draft, from: .edited)
                    editing = false
                } label: {
                    Text("Save")
                        .font(Typography.button)
                        .foregroundStyle(photoTheme?.deep ?? .white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background((photoTheme?.cream ?? Theme.ink), in: Capsule())
                }
                .buttonStyle(CardButtonStyle())
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(20)
            .presentationDetents([.large])
            .photoSheet(photoTheme)
        }
    }
}

/// "This is someone else's report": kept here, left out of the Health Profile and trends.
struct WhoseDocumentCard: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let document: MedicalDocument

    var body: some View {
        Toggle(isOn: Binding(get: { document.isSomeoneElse }, set: { document.isSomeoneElse = $0 })) {
            VStack(alignment: .leading, spacing: 4) {
                Text(document.kind == .labReport ? "This is someone else's report" : "This is someone else's prescription")
                    .font(Typography.subtext)
                    .fixedSize(horizontal: false, vertical: true)
                Text("It stays here, but isn't used in your Health Profile, trends or Care+.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint((photoTheme?.tone ?? document.kind.sky.eyebrow))
        .padding(16)
        .adaptiveGlass(radius: 22)
    }
}
