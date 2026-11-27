import Inject
import SwiftData
import SwiftUI

/// Symptom Registry: an intro until the first note; then the registry is the note deck. Back and Home,
/// the eyebrow and heading, Search live, the ink-drop category chips, then your notes as a deck right on
/// the page (flick, fan, lift, open, + to add). Every note lives in the deck; there's no grid.
struct SymptomRegistryView: View {
    var onHome: () -> Void = {}
    var onAdd: () -> Void = {}
    var onOpen: (SymptomNote) -> Void = { _ in }

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SymptomNote.createdAt, order: .reverse) private var notes: [SymptomNote]
    @State private var search = ""
    /// The search the deck and grid follow: it catches up once typing pauses, so the deck deals again
    /// once rather than on every keystroke while Search live ranks the lines above.
    @State private var settledSearch = ""
    @State private var category: SymptomCategory?

    private var filtered: [SymptomNote] {
        let query = settledSearch.trimmingCharacters(in: .whitespaces)
        return notes.filter { note in
            (category == nil || note.category == category)
                && (query.isEmpty || note.text.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(onBack: { dismiss() }, onHome: onHome)
            if notes.isEmpty {
                SymptomIntro(onStart: onAdd)
            } else {
                registry
            }
        }
        .skyBackground(.symptoms)
        .overlay(alignment: .bottomTrailing) {
            // The deck has its own + under it; when nothing matches there's no deck, so + floats here.
            if !notes.isEmpty, filtered.isEmpty {
                CircleIconButton(systemName: "plus", label: "Add symptom", action: onAdd)
                    .padding(.trailing, ScreenLayout.margin)
                    .padding(.bottom, 8)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.light)
        .enableInjection()
    }

    /// One screen, no scrolling: the header, search and chips at the top, and the deck filling the rest,
    /// so its buttons (fan, Open note, +) sit at the bottom as soon as the registry opens.
    private var registry: some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow(eyebrowLine, color: Sky.symptoms.eyebrow)
            Text("Symptom Registry")
                .font(Typography.heading)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .padding(.top, 6)
                .accessibilityAddTraits(.isHeader)

            // Search live (Construct Design): big type on a rule, the best matches ranked under it.
            SearchLive(text: $search, placeholder: "Search notes", items: searchItems, tone: Sky.symptoms.eyebrow) { item in
                if let note = notes.first(where: { $0.syncID == item.id }) { onOpen(note) }
            }
            .padding(.top, 14)
            .task(id: search) {
                if !search.isEmpty { try? await Task.sleep(for: .milliseconds(320)) }
                guard !Task.isCancelled, settledSearch != search else { return }
                withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { settledSearch = search }
            }

            chips
                .padding(.top, 10)

            let results = filtered
            if results.isEmpty {
                InlineEmptyState(
                    symbol: "magnifyingglass",
                    title: "No notes match",
                    message: "Try another word, or clear the category.",
                    tint: Sky.symptoms.eyebrow
                )
                .padding(.top, 28)
                Spacer(minLength: 0)
            } else {
                // The deck runs edge to edge and takes the rest of the screen; its own parts keep the margins.
                NoteDeck(notes: results, onOpen: onOpen, onAdd: onAdd)
                    .padding(.horizontal, -ScreenLayout.margin)
                    .padding(.top, 4)
                    .frame(maxHeight: .infinity)
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, ScreenLayout.margin)
        .padding(.bottom, 4)
        // The keyboard covers the deck rather than squeezing it.
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    private var eyebrowLine: String {
        let count = notes.count
        guard let last = notes.first else { return "No notes" }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: last.createdAt), to: calendar.startOfDay(for: .now)).day ?? 0
        let when = days == 0 ? "last today" : (days == 1 ? "last yesterday" : "last \(days) days ago")
        return "\(count) note\(count == 1 ? "" : "s") · \(when)"
    }

    /// Each note for Search live: its first few words as the line, its category and date beside it.
    private var searchItems: [SearchLive.Item] {
        notes.map { note in
            SearchLive.Item(
                id: note.syncID,
                title: Self.headline(note.text),
                meta: "\(note.category.title) · \(NoteDates.short(note.createdAt))",
                alsoMatches: note.text
            )
        }
    }

    /// The note's opening words: up to its first comma or full stop, and no more than six words.
    private static func headline(_ text: String) -> String {
        let clause = text.split(whereSeparator: { ".,;!?\n".contains($0) }).first.map(String.init) ?? text
        let words = clause.split(separator: " ").prefix(6)
        return words.joined(separator: " ")
    }

    /// All, then the categories in use with counts, most used first: the ink-drop chips.
    private var chips: some View {
        let used = SymptomCategory.allCases
            .map { option in (option, notes.filter { $0.category == option }.count) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
        return GlideChips(
            chips: [GlideChips.Chip(id: "all", title: "All", symbol: "square.stack.fill", count: notes.count, color: Theme.ink)]
                + used.map { GlideChips.Chip(id: $0.0.rawValue, title: $0.0.title, symbol: $0.0.symbol, count: $0.1, color: $0.0.color) },
            selection: Binding(
                get: { category?.rawValue ?? "all" },
                set: { id in category = SymptomCategory(rawValue: id) }
            )
        )
    }
}

private struct SymptomIntro: View {
    let onStart: () -> Void

    var body: some View {
        EmptyStateView(
            heading: "Symptom Registry",
            art: "Folder",
            tint: Sky.symptoms.eyebrow,
            eyebrow: "No notes yet",
            title: "Log your symptoms to get precise insight",
            message: "Jot down how you feel on a sticky note. It takes a few seconds.",
            benefits: [
                EmptyStateBenefit(symbol: "note.text", title: "Write it your way", detail: "12 notes and 6 writing styles to choose from"),
                EmptyStateBenefit(symbol: "sparkles", title: "Ask Care+", detail: "General guidance on what might help"),
                EmptyStateBenefit(symbol: "point.3.connected.trianglepath.dotted", title: "Find patterns", detail: "See how symptoms link to sleep and activity"),
            ],
            actionTitle: "Log a Symptom",
            action: onStart
        )
    }
}

/// A symptom category as a small tinted capsule with its icon.
struct SymptomTag: View {
    let category: SymptomCategory

    var body: some View {
        Label(category.title, systemImage: category.symbol)
            .font(Typography.caption)
            .fontWeight(.semibold)
            .foregroundStyle(category.color)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(category.color.opacity(0.14), in: Capsule())
            .fixedSize(horizontal: false, vertical: true)
    }
}
