import Charts
import Inject
import SwiftData
import SwiftUI

/// "Your Prescriptions" / "Your Lab Reports": Records and Trends behind the
/// documents bar. One design, two kinds.
struct DocumentsHubView: View {
    enum Tab { case records, trends }

    let kind: DocumentKind
    @Binding var tab: Tab
    var onHome: () -> Void = {}
    var onUpload: () -> Void = {}
    var onOpen: (MedicalDocument) -> Void = { _ in }
    /// Lab Reports: the test-tube icon beside the heading opens the lab tube (`LabReadView`).
    var onRead: () -> Void = {}
    /// Prescriptions: the pills icon beside the heading opens the medicine vial (`PrescriptionVialView`).
    var onVial: () -> Void = {}

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \MedicalDocument.createdAt, order: .reverse) private var allDocuments: [MedicalDocument]

    private var documents: [MedicalDocument] { allDocuments.filter { $0.kind == kind } }

    /// Each kind's colour on the photograph, from its art: Lab Reports the gold of its sphere, Prescriptions
    /// the teal of its weave.
    static func accent(_ kind: DocumentKind) -> Color {
        kind == .prescription ? Color(hex: 0x8FD0CB) : Color(hex: 0xE6C27C)
    }
    /// Home's photograph in the kind's colour: the ground for the hub, a document and capture.
    static func photo(_ kind: DocumentKind) -> PhotoTheme { PhotoTheme.home.accented(accent(kind)) }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(onBack: { dismiss() }, onHome: onHome)
            Group {
                switch tab {
                case .records:
                    DocumentRecords(kind: kind, documents: documents, onOpen: onOpen, onUpload: onUpload, onRead: kind == .labReport ? onRead : onVial)
                case .trends:
                    DocumentTrends(kind: kind, documents: documents, allDocuments: allDocuments, onUpload: onUpload)
                }
            }
            .transition(.opacity)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        // Lab Reports and Prescriptions stand on Home's photograph, blurred and dimmed, in their art's colour
        // (5 Dec; it was the section's pastel sky). No glow behind anything.
        // DESIGN.md › Home › On the photograph.
        .screenEntrance()
        .photoGround(PhotoTheme.home.accented(Self.accent(kind)), still: reduceMotion, inner: true)
        .safeAreaInset(edge: .bottom) {
            DocumentsBar(
                selected: tab == .records ? .records : .trends,
                onRecords: { withAnimation(.snappy) { tab = .records } },
                onUpload: onUpload,
                onTrends: { withAnimation(.snappy) { tab = .trends } }
            )
            // The bar sits outside the ground's environment, so it's handed the photograph itself.
            .environment(\.photoTheme, PhotoTheme.home.accented(Self.accent(kind)))
            .padding(.bottom, 4)
        }
        .toolbar(.hidden, for: .navigationBar)
        // Nothing stays on "Reading…": a reading cut short (the app closed or crashed) starts again here.
        .task { DocumentProcessor.resumeUnfinished(in: modelContext) }
        .enableInjection()
    }
}

// MARK: - Records

/// Records: a count eyebrow and the heading, search, category chips (only the
/// categories in use, with counts), the latest document as the fanned stack with
/// its summary, then everything else as rows grouped by month.
private struct DocumentRecords: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let kind: DocumentKind
    let documents: [MedicalDocument]
    let onOpen: (MedicalDocument) -> Void
    let onUpload: () -> Void
    let onRead: () -> Void

    @Environment(\.modelContext) private var context
    @State private var search = ""
    /// The search the list below follows: it catches up once typing pauses, so the deck and rows
    /// don't reshuffle on every keystroke while Search live ranks the lines above.
    @State private var settledSearch = ""
    @State private var category: DocumentCategory?

    private var filtered: [MedicalDocument] {
        let query = settledSearch.trimmingCharacters(in: .whitespaces)
        return documents.filter { document in
            (category == nil || document.category == category)
                && (query.isEmpty
                    || document.displayTitle.localizedCaseInsensitiveContains(query)
                    || document.summary.localizedCaseInsensitiveContains(query)
                    || document.extractedText.localizedCaseInsensitiveContains(query))
        }
    }

    /// Categories that have documents, most used first.
    private var usedCategories: [CategoryCount] { CategoryCount.counts(of: documents, kind: kind) }

    var body: some View {
        if documents.isEmpty {
            DocumentsIntro(title: kind.recordsTitle, kind: kind, trends: false, onUpload: onUpload)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow(eyebrowLine, color: photoTheme?.tone ?? kind.sky.eyebrow)
                    HStack(alignment: .center, spacing: 10) {
                        Text(kind.recordsTitle)
                            .font(Typography.heading)
                            .lineLimit(1)
                            .minimumScaleFactor(0.4)
                            .accessibilityAddTraits(.isHeader)
                        // Lab Reports: the lab tube, every result read along a tube of blood (DESIGN.md › Documents ›
                        // The lab tube). Prescriptions: the medicine vial, each medicine as Rūna's pillars (› The
                        // medicine vial). A bare line icon in the light, like the top bar's Home, right after the heading.
                        Button(action: onRead) {
                            Image(systemName: kind == .labReport ? "testtube.2" : "pills")
                                .font(Typography.button)
                                .frame(width: 32, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(kind == .labReport ? "Read all your results" : "See your medicines")
                    }
                    .padding(.top, 6)

                    searchField
                        .padding(.top, 18)
                        .task(id: search) {
                            if !search.isEmpty { try? await Task.sleep(for: .milliseconds(320)) }
                            guard !Task.isCancelled, settledSearch != search else { return }
                            withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { settledSearch = search }
                        }

                    chips
                        .padding(.top, 12)

                    let results = filtered
                    if results.isEmpty {
                        InlineEmptyState(
                            symbol: "magnifyingglass",
                            title: "Nothing matches",
                            message: "Try another word, or clear the category.",
                            tint: photoTheme?.tone ?? kind.sky.eyebrow
                        )
                        .padding(.top, 28)
                    } else {
                        Eyebrow(results.count == documents.count ? "Latest" : "Matches", color: (photoTheme?.soft ?? Theme.subtle))
                            .padding(.top, 26)
                        LatestDeck(documents: Array(results.prefix(3)), onOpen: onOpen)
                            .padding(.top, 10)

                        // The deck holds the first three; the rest go by month.
                        ForEach(months(of: Array(results.dropFirst(3))), id: \.month) { group in
                            Eyebrow(group.month.formatted(.dateTime.month(.wide).year()), color: (photoTheme?.soft ?? Theme.subtle))
                                .padding(.top, 24)
                                .padding(.bottom, 10)
                            VStack(spacing: 10) {
                                ForEach(group.documents) { document in
                                    DocumentRow(document: document) { onOpen(document) }
                                        .contextMenu {
                                            Button(role: .destructive) {
                                                DocumentStore.delete(document.fileID)
                                                withAnimation { context.delete(document) }
                                            } label: {
                                                Label("Delete", systemImage: "trash")
                                            }
                                        }
                                }
                            }
                        }
                    }
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private var eyebrowLine: String {
        let count = documents.count
        let noun = count == 1 ? kind.singular.lowercased() : kind.plural.lowercased()
        guard let latest = documents.first else { return "\(count) \(noun)" }
        return "\(count) \(noun) · latest \(latest.createdAt.formatted(.dateTime.day().month(.abbreviated)))"
    }

    /// Search live (Construct Design): big type on a rule, and the best matches ranked under it as
    /// you type, the best one at headline size. The list below keeps filtering too.
    private var searchField: some View {
        SearchLive(
            text: $search,
            // Short enough to show whole in the field ("Search medicines, doc…", 18 Dec).
            placeholder: kind == .prescription ? "Medicine or doctor" : "Test or result",
            items: searchItems,
            tone: photoTheme?.tone ?? kind.sky.eyebrow
        ) { item in
            if let document = documents.first(where: { $0.syncID == item.id }) { onOpen(document) }
        }
    }

    private var searchItems: [SearchLive.Item] {
        documents.map { document in
            SearchLive.Item(
                id: document.syncID,
                title: document.displayTitle,
                meta: "\(document.category.title) · \(document.createdAt.formatted(.dateTime.day().month(.abbreviated)))",
                alsoMatches: document.summary + " " + document.extractedText
            )
        }
    }

    /// All, then the categories in use: the ink-drop chips (`GlideChips`, Construct Design ·
    /// tabs-glide), the chosen one in its category's colour.
    private var chips: some View {
        GlideChips(
            chips: [GlideChips.Chip(id: "all", title: "All", symbol: "square.stack.fill", count: documents.count, color: (photoTheme?.cream ?? Theme.ink))]
                + usedCategories.map {
                    GlideChips.Chip(id: chipID($0.category), title: $0.category.title, symbol: $0.category.symbol, count: $0.count,
                                    color: photoTheme == nil ? $0.category.color : $0.category.color.mix(with: .white, by: 0.25))
                },
            selection: Binding(
                get: { chipID(category) },
                set: { id in category = usedCategories.first { chipID($0.category) == id }?.category }
            ),
            words: photoTheme.map { $0.cream.opacity(0.8) } ?? Theme.ink.opacity(0.7),
            wordsOnDrop: photoTheme?.deep ?? .white
        )
    }

    private func chipID(_ category: DocumentCategory?) -> String {
        category.map { String(describing: $0) } ?? "all"
    }

    private struct MonthGroup {
        let month: Date
        let documents: [MedicalDocument]
    }

    /// Documents grouped by month, newest first.
    private func months(of documents: [MedicalDocument]) -> [MonthGroup] {
        let calendar = Day.calendar
        var groups: [MonthGroup] = []
        for document in documents {
            let month = calendar.dateInterval(of: .month, for: document.createdAt)?.start ?? document.createdAt
            if let last = groups.last, last.month == month {
                groups[groups.count - 1] = MonthGroup(month: month, documents: last.documents + [document])
            } else {
                groups.append(MonthGroup(month: month, documents: [document]))
            }
        }
        return groups
    }
}

// MARK: - Trends

/// Trends: first how results (Lab Reports) or medicines (Prescriptions) actually
/// changed, each with Care+'s take (`LabTrendsSection`, `PrescriptionTrendsSection`);
/// then the uploads: three headline numbers, uploads per month against the other
/// kind, what the documents cover by category, and where they came from.
private struct DocumentTrends: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let kind: DocumentKind
    let documents: [MedicalDocument]
    let allDocuments: [MedicalDocument]
    let onUpload: () -> Void

    var body: some View {
        if documents.isEmpty {
            DocumentsIntro(title: kind.trendsTitle, kind: kind, trends: true, onUpload: onUpload)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Eyebrow("Since \(firstDate.formatted(.dateTime.month(.abbreviated).year()))", color: photoTheme?.tone ?? kind.sky.eyebrow)
                    Text(kind.trendsTitle)
                        .font(Typography.heading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, 6)

                    if kind == .labReport {
                        LabTrendsSection(documents: documents) { uploads }
                    } else {
                        PrescriptionTrendsSection(documents: documents) { uploads }
                    }
                }
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
    }

    /// The upload counts: the Uploads subtab.
    private var uploads: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                statTile("Total", value: "\(documents.count)", symbol: kind.symbol, tint: kind.color)
                statTile("This month", value: "\(documents.filter { isThisMonth($0.createdAt) }.count)", symbol: "calendar", tint: Theme.Metric.blue)
                statTile("Read by Care+", value: "\(Int((share { $0.isAISummary } * 100).rounded()))%", symbol: "sparkles", tint: Theme.Metric.purple)
            }

            UploadsChart(kind: kind, allDocuments: allDocuments)

            ChartCard(title: kind == .prescription ? "What they treat" : "What they test", trailing: "\(categoryCounts.count) categories") {
                VStack(spacing: 12) {
                    ForEach(categoryCounts) { item in
                        CategoryBar(category: item.category, count: item.count, total: documents.count)
                    }
                }
                .padding(.top, 4)
            }

            ChartCard(title: "Where they came from") {
                HStack(spacing: 8) {
                    ForEach(DocumentSource.allCases) { source in
                        let count = documents.filter { $0.source == source }.count
                        VStack(spacing: 6) {
                            Image(systemName: sourceSymbol(source))
                                .font(Typography.subtext)
                                .foregroundStyle(count > 0 ? kind.color : (photoTheme?.soft ?? Theme.subtle))
                                .frame(width: 40, height: 40)
                                .background((count > 0 ? kind.color : (photoTheme?.soft ?? Theme.subtle)).opacity(0.14), in: Circle())
                            Text("\(count)")
                                .font(Typography.numeral(22))
                                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                            Text(source.title)
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private var firstDate: Date { documents.map(\.createdAt).min() ?? .now }

    private var categoryCounts: [CategoryCount] { CategoryCount.counts(of: documents, kind: kind) }

    private func statTile(_ label: String, value: String, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .font(Typography.caption)
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(tint.opacity(0.15), in: Circle())
            Text(value)
                .font(Typography.numeral(28))
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 22)
        .accessibilityElement(children: .combine)
    }

    private func sourceSymbol(_ source: DocumentSource) -> String {
        switch source {
        case .scan: "doc.viewfinder"
        case .photos: "photo"
        case .files: "folder"
        }
    }

    private func share(_ matches: (MedicalDocument) -> Bool) -> Double {
        guard !documents.isEmpty else { return 0 }
        return Double(documents.filter(matches).count) / Double(documents.count)
    }

    private func isThisMonth(_ date: Date) -> Bool {
        Day.calendar.isDate(date, equalTo: .now, toGranularity: .month)
    }
}

/// How many documents are in a category.
private struct CategoryCount: Identifiable {
    let category: DocumentCategory
    let count: Int
    var id: DocumentCategory { category }

    /// Categories in use for `kind`, most used first.
    static func counts(of documents: [MedicalDocument], kind: DocumentKind) -> [CategoryCount] {
        DocumentCategory.options(for: kind)
            .map { option in CategoryCount(category: option, count: documents.filter { $0.category == option }.count) }
            .filter { $0.count > 0 }
            .sorted { $0.count > $1.count }
    }
}

/// A category's share: icon, name, count and a bar in its colour.
private struct CategoryBar: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let category: DocumentCategory
    let count: Int
    let total: Int

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: category.symbol)
                .font(Typography.caption)
                .foregroundStyle(category.color)
                .frame(width: 30, height: 30)
                .background(category.color.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(category.title)
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    Spacer()
                    Text("\(count)")
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
                GeometryReader { geo in
                    Capsule().fill(category.color.opacity(0.15))
                        .overlay(alignment: .leading) {
                            Capsule().fill(category.color)
                                .frame(width: max(8, geo.size.width * CGFloat(count) / CGFloat(max(total, 1))))
                        }
                }
                .frame(height: 6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(category.title): \(count) of \(total)")
    }
}

/// Uploads per month for the last six months: this kind against the other, side by side.
private struct UploadsChart: View {
    let kind: DocumentKind
    let allDocuments: [MedicalDocument]

    private struct Bar: Identifiable {
        let month: String
        let kind: String
        let count: Int
        var id: String { month + kind }
    }

    private var other: DocumentKind { kind == .prescription ? .labReport : .prescription }

    private var bars: [Bar] {
        let calendar = Day.calendar
        let start = calendar.dateInterval(of: .month, for: .now)?.start ?? .now
        return (0..<6).reversed().flatMap { offset -> [Bar] in
            guard let month = calendar.date(byAdding: .month, value: -offset, to: start) else { return [] }
            let label = month.formatted(.dateTime.month(.abbreviated))
            let inMonth = allDocuments.filter { calendar.isDate($0.createdAt, equalTo: month, toGranularity: .month) }
            return [
                Bar(month: label, kind: kind.plural, count: inMonth.filter { $0.kind == kind }.count),
                Bar(month: label, kind: other.plural, count: inMonth.filter { $0.kind == other }.count),
            ]
        }
    }

    var body: some View {
        ChartCard(title: "Added per month", trailing: "Last 6 months") {
            Chart(bars) { bar in
                BarMark(x: .value("Month", bar.month), y: .value("Added", bar.count), width: .fixed(12))
                    .foregroundStyle(by: .value("Kind", bar.kind))
                    .position(by: .value("Kind", bar.kind))
                    .cornerRadius(4)
            }
            .chartForegroundStyleScale([kind.plural: kind.color, other.plural: other.color.opacity(0.45)])
            .chartLegend(position: .bottom, alignment: .leading, spacing: 12)
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks { value in
                    AxisValueLabel {
                        if let month = value.as(String.self) {
                            Text(month).font(Typography.caption)
                        }
                    }
                }
            }
            .frame(height: 170)
            .accessibilityLabel("Added per month, \(kind.plural.lowercased()) against \(other.plural.lowercased())")
        }
    }
}

// MARK: - Pieces

/// Empty state for Records and Trends: the heading, the folder on its glowing
/// disc, what Care+ does with a document, and the upload button.
private struct DocumentsIntro: View {
    let title: String
    let kind: DocumentKind
    /// Trends says it fills in after the first upload.
    let trends: Bool
    let onUpload: () -> Void

    var body: some View {
        let isPrescription = kind == .prescription
        EmptyStateView(
            heading: title,
            art: "MediFolder",
            tint: isPrescription ? Sky.prescriptions.eyebrow : Sky.labs.eyebrow,
            eyebrow: trends ? "No trends yet" : (isPrescription ? "No prescriptions yet" : "No reports yet"),
            title: trends
                ? "Trends appear after your first \(kind.singular.lowercased())"
                : kind.introLine.replacingOccurrences(of: "\n", with: " "),
            message: isPrescription
                ? "Scan a paper prescription or add a photo. Care+ reads it and lists what you were given."
                : "Scan a paper report or upload a PDF. Care+ reads it and pulls out what matters.",
            benefits: trends ? [] : [
                EmptyStateBenefit(symbol: "doc.viewfinder", title: isPrescription ? "Scan in seconds" : "Scan or upload", detail: "Paper, photos or PDFs, up to 10 pages"),
                EmptyStateBenefit(symbol: "sparkles", title: "A plain-language summary", detail: isPrescription ? "What each medicine is for, in simple words" : "What each result means, in simple words"),
                EmptyStateBenefit(symbol: "chart.line.uptrend.xyaxis", title: "Trends over time", detail: "See how your \(kind.plural.lowercased()) add up month by month"),
            ],
            actionTitle: isPrescription ? "Scan a Prescription" : "Upload a Lab Report",
            actionSymbol: isPrescription ? "doc.viewfinder" : "arrow.up.doc",
            action: onUpload,
            footnote: "Read on this iPhone when it can, otherwise on Veya Health's servers. Stored encrypted."
        )
    }
}

/// The latest three as a deck (`PeekDeck`): the front card in full, the next two peeking
/// above it, smaller. Swipe the front card sideways to bring the next one
/// forward (it wraps round); tap it to open. Page dots show which is in front.
private struct LatestDeck: View {
    let documents: [MedicalDocument]
    let onOpen: (MedicalDocument) -> Void

    var body: some View {
        PeekDeck(items: documents, onOpen: onOpen, label: { $0.displayTitle }) { document, position, count in
            DeckCard(document: document, position: position, count: count)
        }
    }
}

/// One card in the deck: a white card washed with the category's colour at the
/// top, the first page tilted beside the title, the summary, and its place in the deck.
private struct DeckCard: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let document: MedicalDocument
    let position: Int
    let count: Int

    var body: some View {
        let category = document.category
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                DocumentThumbnail(document: document)
                    .frame(width: 84, height: 108)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder((photoTheme?.cream ?? Theme.ink).opacity(0.08), lineWidth: 1))
                    .compositingGroup()
                    .shadow(color: (photoTheme?.deep ?? Theme.ink).opacity(0.12), radius: 8, y: 5)
                    .rotationEffect(.degrees(-4))
                VStack(alignment: .leading, spacing: 6) {
                    CategoryTag(category: category)
                    Text(document.isProcessing ? "Reading…" : document.displayTitle)
                        .font(Typography.cardTitle)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(NoteDates.day(document.createdAt)) · \(document.source.title)")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
                Spacer(minLength: 0)
            }

            Text(document.summary.isEmpty ? "Tap to see the pages and the text Care+ read." : document.summary)
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            HStack {
                Text("\(position) of \(count)")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                Spacer()
                HStack(spacing: 4) {
                    Text("Open")
                    Image(systemName: "arrow.right")
                }
                .font(Typography.caption)
                .foregroundStyle(photoTheme?.deep ?? .white)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background((photoTheme?.cream ?? Theme.ink), in: Capsule())
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 280)
        .background {
            let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
            shape
                // On the photograph its smoked glass; on a sky, white.
                .fill(photoTheme == nil ? Color.white : Color.clear)
                .adaptiveGlass(radius: 26, shadow: false)
                .overlay(
                    shape.fill(LinearGradient(colors: [category.color.opacity(photoTheme == nil ? 0.16 : 0.22), category.color.opacity(0)], startPoint: .top, endPoint: .center))
                )
                .overlay(shape.strokeBorder((photoTheme?.cream ?? Theme.ink).opacity(0.05), lineWidth: 1))
                .shadow(color: (photoTheme?.deep ?? Theme.ink).opacity(0.10), radius: 16, y: 10)
        }
    }
}

/// A document as a row: the first page, title, date and category, and a line of summary.
private struct DocumentRow: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let document: MedicalDocument
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                DocumentThumbnail(document: document)
                    .frame(width: 58, height: 74)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder((photoTheme?.cream ?? Theme.ink).opacity(0.06), lineWidth: 1))
                VStack(alignment: .leading, spacing: 4) {
                    Text(document.isProcessing ? "Reading…" : document.displayTitle)
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        Text(document.createdAt.formatted(.dateTime.day().month(.abbreviated)))
                        Text("·")
                        Image(systemName: document.category.symbol)
                            .foregroundStyle(document.category.color)
                        Text(document.category.title)
                    }
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
                    if let status = document.listStatus {
                        Text(status)
                            .font(Typography.caption)
                            .foregroundStyle(document.readFailure.isEmpty ? (photoTheme?.soft ?? Theme.subtle) : Theme.Metric.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !document.summary.isEmpty {
                        Text(document.summary)
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(Typography.caption)
                    .fontWeight(.bold)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
            .padding(10)
            .adaptiveGlass(radius: 20)
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(document.displayTitle), \(document.category.title), \(NoteDates.short(document.createdAt))")
        .accessibilityAddTraits(.isButton)
    }
}

/// A document's category as a small tinted capsule with its icon.
struct CategoryTag: View {
    let category: DocumentCategory
    @Environment(\.photoTheme) private var photoTheme

    var body: some View {
        // On a photograph, a lighter shade of the colour, so it reads on the dark glass.
        let color = photoTheme == nil ? category.color : category.color.mix(with: .white, by: 0.35)
        Label(category.title, systemImage: category.symbol)
            .font(Typography.caption)
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(category.color.opacity(photoTheme == nil ? 0.14 : 0.22), in: Capsule())
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// First page of a document, filling its frame; a spinner while it's being read.
struct DocumentThumbnail: View {
    let document: MedicalDocument

    var body: some View {
        ZStack {
            Theme.surface
            if let image = DocumentStore.thumbnail(for: document.fileID) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
            if document.isProcessing {
                ProgressView()
                    .padding(10)
                    .background(.ultraThinMaterial, in: Circle())
            }
        }
        .clipped()
    }
}
