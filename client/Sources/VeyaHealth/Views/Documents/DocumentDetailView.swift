import Inject
import SwiftData
import SwiftUI

/// One document: its pages, the title (tap to rename), date and category (tap to
/// change), Care+'s summary and the text read from it.
struct DocumentDetailView: View {
    /// The photograph this screen stands on (it sets it for what's inside, so its own words read it from here):
    /// Home's, in the kind's colour. DESIGN.md › Home › On the photograph.
    private var photoTheme: PhotoTheme? { DocumentsHubView.photo(document.kind) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let document: MedicalDocument
    var onHome: () -> Void = {}
    var onRecords: () -> Void = {}
    var onUpload: () -> Void = {}
    var onTrends: () -> Void = {}

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0
    @State private var renaming = false
    @State private var titleDraft = ""
    @State private var showsText = false
    /// The pages full screen, from the eye button or a tap on a page.
    @State private var viewing = false
    /// Every document, to name the one this repeats.
    @Query private var allDocuments: [MedicalDocument]

    private var category: Binding<DocumentCategory> {
        Binding(get: { document.category }, set: { document.categoryID = $0.rawValue })
    }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(onBack: { dismiss() }, onHome: onHome)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    pages

                    // Opens the pages full screen (so does a tap on a page): the async button
                    // (Construct Design) as a plain step.
                    AsyncButton(
                        label: "See in full screen",
                        leadingSymbol: "arrow.up.left.and.arrow.down.right",
                        tone: (photoTheme?.cream ?? Theme.ink),
                        ink: photoTheme?.deep ?? .white,
                        instant: true,
                        showsLine: false,
                        compact: true
                    ) {
                        viewing = true
                    }
                    .frame(maxWidth: .infinity)
                    .disabled(document.isProcessing && document.pageCount == 0)

                    Eyebrow("\(document.kind.singular) · \(document.source.title)", color: photoTheme?.tone ?? document.kind.sky.eyebrow)
                        .padding(.top, 20)

                    Button {
                        titleDraft = document.title
                        renaming = true
                    } label: {
                        Text(document.isProcessing ? "Reading your \(document.kind.singular.lowercased())…" : document.displayTitle)
                            .font(Typography.cardTitle)
                            .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.plain)
                    .disabled(document.isProcessing)
                    .accessibilityHint("Rename")
                    .padding(.top, 6)

                    HStack(spacing: 8) {
                        DocumentDateButton(document: document)
                            .disabled(document.isProcessing)
                        Spacer(minLength: 8)
                        Menu {
                            Picker("Category", selection: category) {
                                ForEach(DocumentCategory.options(for: document.kind)) { option in
                                    Label(option.title, systemImage: option.symbol).tag(option)
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                CategoryTag(category: document.category)
                                Image(systemName: "chevron.down")
                                    .font(Typography.caption)
                                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            }
                        }
                        .accessibilityLabel("Category, \(document.category.title). Change")
                    }
                    .padding(.top, 8)

                    if document.isProcessing {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Care+ is reading the text")
                                .font(Typography.subtext)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        }
                        .padding(.top, 18)
                    } else {
                        DocumentReadingStatus(document: document, documents: allDocuments)
                            .padding(.top, 18)

                        if !document.summary.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Label("Care+ summary", systemImage: "sparkles")
                                    .font(Typography.caption)
                                    .foregroundStyle(photoTheme?.tone ?? Sky.myHealth.eyebrow)
                                Text(document.summary)
                                    .font(Typography.subtext)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("Summarised by Care+ from the document's text. It can make mistakes; check anything important with your doctor or pharmacist.")
                                    .font(Typography.caption)
                                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .adaptiveGlass(radius: 24)
                            .padding(.top, 18)
                        }

                        DocumentValuesCard(document: document)
                            .padding(.top, 12)

                        WhoseDocumentCard(document: document)
                            .padding(.top, 12)

                        if document.extractedText.isEmpty && document.readFailure.isEmpty && !document.awaitingServer {
                            InlineEmptyState(
                                symbol: "text.magnifyingglass",
                                title: "No text found",
                                message: "Nothing could be read from this document. Try scanning it again in good light."
                            )
                            .padding(.top, 12)
                        } else {
                            VStack(alignment: .leading, spacing: 0) {
                                Button {
                                    withAnimation(.snappy) { showsText.toggle() }
                                } label: {
                                    HStack {
                                        Label("Text from the document", systemImage: "doc.plaintext")
                                            .font(Typography.subtext)
                                        Spacer()
                                        Image(systemName: "chevron.down")
                                            .font(Typography.caption)
                                            .fontWeight(.bold)
                                            .rotationEffect(.degrees(showsText ? 180 : 0))
                                    }
                                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if showsText {
                                    Text(document.extractedText)
                                        .font(Typography.caption)
                                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.top, 12)
                                        .transition(.opacity)
                                }
                            }
                            .padding(16)
                            .adaptiveGlass(radius: 22)
                            .padding(.top, 12)
                        }
                    }
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        // Home's photograph seen from inside, as Lab Reports and Prescriptions (DESIGN.md › Home › On the photograph).
        .screenEntrance()
        .photoGround(DocumentsHubView.photo(document.kind), still: reduceMotion, inner: true)
        .safeAreaInset(edge: .bottom) {
            DocumentsBar(selected: .none, onRecords: onRecords, onUpload: onUpload, onTrends: onTrends)
                .environment(\.photoTheme, DocumentsHubView.photo(document.kind))
                .padding(.bottom, 4)
        }
        .alert("Rename", isPresented: $renaming) {
            TextField("Title", text: $titleDraft)
            Button("Save") { document.title = titleDraft.trimmingCharacters(in: .whitespacesAndNewlines) }
            Button("Cancel", role: .cancel) {}
        }
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(isPresented: $viewing) {
            DocumentPagesViewer(document: document, page: $page)
                .environment(\.photoTheme, nil)
        }
        // A reading cut short (the app closed mid-reading) starts again when the document is opened.
        .task {
            if document.isProcessing && !DocumentProcessor.isReading(document) { await DocumentProcessor.process(document) }
        }
        .enableInjection()
    }

    /// Swipeable pages straight on the sky (no card), with the page count when there's more than
    /// one. A tap on a page opens them full screen, as does "See in full screen" under them.
    private var pages: some View {
        TabView(selection: $page) {
            ForEach(0..<max(document.pageCount, 1), id: \.self) { index in
                Group {
                    if let image = DocumentStore.page(for: document.fileID, index: index) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .shadow(color: (photoTheme?.deep ?? Theme.ink).opacity(0.12), radius: 10, y: 6)
                            .padding(20)
                    } else {
                        Color.clear
                    }
                }
                .tag(index)
                .contentShape(Rectangle())
                .onTapGesture { viewing = true }
                .accessibilityLabel("Page \(index + 1) of \(document.pageCount)")
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Opens it full screen")
            }
        }
        .tabViewStyle(.page(indexDisplayMode: document.pageCount > 1 ? .automatic : .never))
        .frame(height: 340)
    }
}

// MARK: - Full screen

/// A document's pages full screen on dark: swipe between pages, pinch to zoom (up to 5×),
/// double-tap to zoom in or back out, drag to look around while zoomed. Close top-left, the page
/// count top-centre.
private struct DocumentPagesViewer: View {
    let document: MedicalDocument
    @Binding var page: Int

    @Environment(\.dismiss) private var dismiss
    /// While a page is zoomed in, dragging moves it instead of turning the page.
    @State private var zoomed = false

    private var count: Int { max(document.pageCount, 1) }

    var body: some View {
        ZStack {
            Theme.ink.ignoresSafeArea()

            TabView(selection: $page) {
                ForEach(0..<count, id: \.self) { index in
                    Group {
                        if let image = DocumentStore.page(for: document.fileID, index: index) {
                            ZoomablePage(image: image, zoomed: $zoomed)
                        } else {
                            Color.clear
                        }
                    }
                    .tag(index)
                    .accessibilityLabel("Page \(index + 1) of \(count)")
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            // Zoomed in, a drag moves the page rather than turning it.
            .scrollDisabled(zoomed)
            .ignoresSafeArea()
        }
        .overlay(alignment: .top) {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(Typography.subtext)
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.14), in: Circle())
                }
                .buttonStyle(CardButtonStyle())
                .accessibilityLabel("Close")
                Spacer()
                if count > 1 {
                    Text("\(page + 1) of \(count)")
                        .font(Typography.caption)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(.white.opacity(0.14), in: Capsule())
                        .contentTransition(.numericText())
                        .animation(.snappy, value: page)
                }
                Spacer()
                // Balances the close button so the count sits in the middle.
                Color.clear.frame(width: 44, height: 44)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .statusBarHidden()
        .preferredColorScheme(.dark)
    }
}

/// One page you can pinch, double-tap and drag. It never drifts off: when you let go it springs
/// back so the page still covers the screen where it can.
private struct ZoomablePage: View {
    let image: UIImage
    @Binding var zoomed: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    private static let maxScale: CGFloat = 5

    var body: some View {
        GeometryReader { proxy in
            let fitted = fittedSize(in: proxy.size)
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: fitted.width, height: fitted.height)
                .scaleEffect(scale)
                .offset(offset)
                .frame(width: proxy.size.width, height: proxy.size.height)
                .contentShape(Rectangle())
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in
                            scale = min(Self.maxScale, max(0.9, lastScale * value.magnification))
                        }
                        .onEnded { _ in
                            settle(fitted: fitted, in: proxy.size)
                        }
                )
                .simultaneousGesture(
                    scale > 1.01
                        ? DragGesture()
                            .onChanged { value in
                                offset = CGSize(
                                    width: lastOffset.width + value.translation.width,
                                    height: lastOffset.height + value.translation.height
                                )
                            }
                            .onEnded { _ in
                                settle(fitted: fitted, in: proxy.size)
                            }
                        : nil
                )
                .onTapGesture(count: 2) {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.82)) {
                        if scale > 1.01 {
                            reset()
                        } else {
                            scale = 2.5
                            lastScale = 2.5
                            zoomed = true
                        }
                    }
                }
        }
        .accessibilityElement()
        .accessibilityAddTraits(.isImage)
        .accessibilityHint("Pinch or double-tap to zoom")
        .onDisappear { reset() }
    }

    /// The page's size when it just fits the screen.
    private func fittedSize(in bounds: CGSize) -> CGSize {
        guard image.size.width > 0, image.size.height > 0 else { return bounds }
        let ratio = min(bounds.width / image.size.width, bounds.height / image.size.height)
        return CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
    }

    /// Back to fit when zoomed out past it; otherwise keep the page's edges from leaving the screen.
    private func settle(fitted: CGSize, in bounds: CGSize) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.82)) {
            if scale <= 1.01 {
                reset()
                return
            }
            let spareX = max(0, (fitted.width * scale - bounds.width) / 2)
            let spareY = max(0, (fitted.height * scale - bounds.height) / 2)
            offset = CGSize(
                width: min(spareX, max(-spareX, offset.width)),
                height: min(spareY, max(-spareY, offset.height))
            )
            lastScale = scale
            lastOffset = offset
            zoomed = true
        }
    }

    private func reset() {
        scale = 1
        lastScale = 1
        offset = .zero
        lastOffset = .zero
        zoomed = false
    }
}
