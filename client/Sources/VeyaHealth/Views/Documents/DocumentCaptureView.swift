import AVFoundation
import Inject
import PDFKit
import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

/// "Scan Your Prescription" / "Upload Your Lab Report": scan with the camera, or add
/// from Photos or Files, check the pages, then save.
struct DocumentCaptureView: View {
    /// The photograph this screen stands on (it sets it for what's inside, so its own words read it from here):
    /// Home's, in the kind's colour. DESIGN.md › Home › On the photograph.
    private var photoTheme: PhotoTheme? { DocumentsHubView.photo(kind) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let kind: DocumentKind
    var onHome: () -> Void = {}
    var onRecords: () -> Void = {}
    var onTrends: () -> Void = {}
    var onSaved: (MedicalDocument) -> Void = { _ in }

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var pages: [UIImage] = []
    /// A PDF from Files, kept as it is (its pages are drawn when they show, and saved one at a time with their own
    /// text), so a 40-page report never sits in memory as 40 pictures.
    /// Open (unlocked, when it had a password): its pages are drawn and saved from this document, never re-read from
    /// the file, whose bytes stay encrypted.
    @State private var pdf: PDFDocument?
    /// A PDF from Files that has a password, while its password is asked for. The password lives only in `password`
    /// while the alert is up, and is cleared as soon as it's tried or the alert is cancelled: never stored or sent.
    @State private var lockedPDF: Data?
    @State private var password = ""
    @State private var askingPassword = false
    @State private var wrongPassword = false
    @State private var saving = false
    @State private var source: DocumentSource = .scan
    @State private var pageIndex = 0
    @State private var showScanner = false
    @State private var showImporter = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var message: String?

    var body: some View {
        VStack(spacing: 0) {
            TopBar(onBack: { dismiss() }, onHome: onHome)
            VStack(alignment: .leading, spacing: 16) {
                Text(kind.captureTitle)
                    .font(Typography.heading)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .accessibilityAddTraits(.isHeader)
                frame
            }
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.bottom, 8)
        }
        // Home's photograph seen from inside, as Lab Reports and Prescriptions (DESIGN.md › Home › On the photograph).
        .screenEntrance(.zoom)
        .photoGround(DocumentsHubView.photo(kind), still: reduceMotion, inner: true)
        .safeAreaInset(edge: .bottom) {
            DocumentsBar(
                selected: .none,
                centerSymbol: pageCount == 0 ? "doc.viewfinder" : "checkmark",
                centerLabel: pageCount == 0 ? "Scan" : (saving ? "Saving" : "Save"),
                onRecords: onRecords,
                onUpload: { pageCount == 0 ? startScan() : save() },
                onTrends: onTrends
            )
            .environment(\.photoTheme, DocumentsHubView.photo(kind))
            .padding(.bottom, 4)
        }
        .fullScreenCover(isPresented: $showScanner) {
            DocumentScanner { images in
                showScanner = false
                use(images, from: .scan)
            } onCancel: {
                showScanner = false
            }
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.pdf, .image]) { result in
            importFile(result)
        }
        // iOS's own alert, as Rename asks for a title (DESIGN.md: system-drawn pieces keep iOS's font).
        .alert("This PDF has a password", isPresented: $askingPassword) {
            SecureField("Password", text: $password)
            Button("Open", action: unlockPDF)
            Button("Cancel", role: .cancel, action: cancelUnlock)
        } message: {
            if wrongPassword {
                Text("That password didn't open it. Try again.")
            }
        }
        .onChange(of: photoItems) { _, items in
            Task { await loadPhotos(items) }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.light)
        .enableInjection()
    }

    // MARK: Frame

    /// Pages to check and save: the PDF's (up to `DocumentStore.maxPages`) or the scan's and photos'.
    private var pageCount: Int {
        pdf.map { min($0.pageCount, DocumentStore.maxPages) } ?? pages.count
    }

    @ViewBuilder private var frame: some View {
        if pageCount == 0 {
            start
        } else {
            preview
        }
    }

    /// Before anything is captured: a dashed glass drop zone with the camera as
    /// the main way in, Photos and Files beside it, and three scanning tips.
    private var start: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 14) {
                    Image(systemName: "doc.viewfinder")
                        .font(Typography.heading)
                        .fontWeight(.light)
                        .foregroundStyle((photoTheme?.tone ?? kind.sky.eyebrow))
                        .frame(width: 84, height: 84)
                        .background(kind.color.opacity(0.16), in: Circle())
                    Text("Scan with the camera")
                        .font(Typography.cardTitle)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    Text(message ?? "Edges are found for you, and you can scan several pages in one go.")
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 260)
                    // The async button (Construct Design), as a plain step: it springs and opens the camera.
                    AsyncButton(label: "Open camera", leadingSymbol: "camera.fill", tone: (photoTheme?.cream ?? Theme.ink), ink: photoTheme?.deep ?? .white, instant: true, showsLine: false) {
                        startScan()
                    }
                    .padding(.top, 4)
                }
                .padding(.vertical, 28)
                .frame(maxWidth: .infinity)
                .adaptiveGlass(radius: 28, shadow: false)
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder((photoTheme?.tone ?? kind.sky.eyebrow).opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [6, 6]))
                        .padding(6)
                )
                // The whole drop zone opens the camera too.
                .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .onTapGesture(perform: startScan)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, startScan)
                .accessibilityLabel("Scan with the camera")

                HStack(spacing: 10) {
                    PhotosPicker(selection: $photoItems, maxSelectionCount: 10, matching: .images) {
                        MainActorLabel { sourceTile("Photos", detail: "Up to 10", symbol: "photo.on.rectangle") }
                    }
                    Button { showImporter = true } label: {
                        sourceTile("Files", detail: "PDF or image", symbol: "folder.fill")
                    }
                }
                .buttonStyle(CardButtonStyle())

                HStack(spacing: 0) {
                    tip("Flat surface", symbol: "rectangle.portrait")
                    tip("Good light", symbol: "sun.max")
                    tip("All 4 corners", symbol: "viewfinder")
                }
                .padding(.vertical, 14)
                .adaptiveGlass(radius: 22, shadow: false)

                Label("Read on this iPhone when it can, otherwise on Veya Health's servers. Stored encrypted.", systemImage: "lock.fill")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .padding(.top, 2)
            }
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
    }

    private func sourceTile(_ title: String, detail: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.tone ?? kind.sky.eyebrow))
                .frame(width: 38, height: 38)
                .background(kind.color.opacity(0.16), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(Typography.subtext)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                Text(detail)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .adaptiveGlass(radius: 20, shadow: false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Add from \(title)")
    }

    private func tip(_ title: String, symbol: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            Text(title)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// Captured pages to check before saving, with add and start-over buttons.
    private var preview: some View {
        VStack(spacing: 12) {
            TabView(selection: $pageIndex) {
                ForEach(0..<pageCount, id: \.self) { index in
                    pageImage(index)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .shadow(color: (photoTheme?.deep ?? Theme.ink).opacity(0.12), radius: 10, y: 6)
                        .padding(.horizontal, 36)
                        .padding(.vertical, 22)
                        .tag(index)
                        .accessibilityLabel("Page \(index + 1) of \(pageCount)")
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(maxHeight: .infinity)
            .adaptiveGlass(radius: 28, shadow: false)
            .overlay(alignment: .topLeading) {
                Text("\(pageIndex + 1) of \(pageCount)")
                    .font(Typography.caption)
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.white, in: Capsule())
                    .padding(14)
            }

            HStack(spacing: 10) {
                PhotosPicker(selection: $photoItems, maxSelectionCount: 10, matching: .images) {
                    MainActorLabel { actionChip("Photos", symbol: "photo") }
                }
                Button { showImporter = true } label: {
                    actionChip("Files", symbol: "folder")
                }
                Button {
                    withAnimation { pages = []; pdf = nil; pageIndex = 0; message = nil }
                } label: {
                    actionChip("Start over", symbol: "arrow.counterclockwise")
                }
            }
            .buttonStyle(CardButtonStyle())
            Text("Tap Save below when the pages look right.")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
        }
    }

    /// One page to check: a captured picture, or a PDF page drawn when it shows.
    @ViewBuilder private func pageImage(_ index: Int) -> some View {
        if let pdf, let page = pdf.page(at: index) {
            PDFPagePicture(page: page)
        } else if pages.indices.contains(index) {
            Image(uiImage: pages[index])
                .resizable()
                .scaledToFit()
        }
    }

    private func actionChip(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(Typography.caption)
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(.horizontal, 12)
            .frame(height: 36)
            .frame(maxWidth: .infinity)
            .adaptiveGlass(radius: 18, shadow: false)
    }

    // MARK: Capture

    private func startScan() {
        guard VNDocumentCameraViewController.isSupported else {
            Toasts.shared.warning("Scanning needs a camera", "Add your \(kind.singular.lowercased()) from Photos or Files instead.")
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied, .restricted:
            // The scanner would open on a black screen: say why, and where to change it.
            Toasts.shared.error("Camera access is off", "Allow it in Settings, or add your \(kind.singular.lowercased()) from Photos or Files.",
                                id: "camera", action: "Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { _ = await UIApplication.shared.open(url) }
            }
        default:
            showScanner = true
        }
    }

    private func use(_ images: [UIImage], from newSource: DocumentSource) {
        guard !images.isEmpty else { return }
        withAnimation {
            pages = images
            pdf = nil
            source = newSource
            pageIndex = 0
            message = nil
        }
    }

    private func loadPhotos(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        var images: [UIImage] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                images.append(image)
            }
        }
        photoItems = []
        use(images, from: .photos)
    }

    private func importFile(_ result: Result<URL, Error>) {
        guard case let .success(url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: url) else {
            Toasts.shared.error("That file couldn't be opened", "Try a PDF or an image.")
            return
        }
        // A PDF with a password (how many labs email reports): ask for it, then carry on as with any PDF.
        if url.pathExtension.lowercased() == "pdf", let locked = PDFDocument(data: data), locked.isLocked {
            lockedPDF = data
            password = ""
            wrongPassword = false
            askingPassword = true
            return
        }
        if url.pathExtension.lowercased() == "pdf", let document = DocumentStore.openPDF(data), document.pageCount > 0 {
            usePDF(document)
        } else if let image = UIImage(data: data) {
            use([image], from: .files)
        } else {
            Toasts.shared.error("That file couldn't be opened", "Try a PDF or an image.")
        }
    }

    /// "Open" on the password alert: unlocks the PDF, or says the password didn't open it and asks again.
    private func unlockPDF() {
        let tried = password
        password = ""
        guard let data = lockedPDF else { return }
        if let document = DocumentStore.openPDF(data, password: tried), document.pageCount > 0 {
            lockedPDF = nil
            wrongPassword = false
            usePDF(document)
        } else {
            wrongPassword = true
            // Asked again once this alert has gone (one presented while it leaves wouldn't show).
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                if lockedPDF != nil { askingPassword = true }
            }
        }
    }

    /// "Cancel" on the password alert: nothing is added.
    private func cancelUnlock() {
        password = ""
        lockedPDF = nil
        wrongPassword = false
    }

    private func usePDF(_ document: PDFDocument) {
        withAnimation {
            pages = []
            pdf = document
            source = .files
            pageIndex = 0
            message = nil
        }
        if document.pageCount > DocumentStore.maxPages {
            Toasts.shared.warning("Only the first \(DocumentStore.maxPages) pages were added",
                                  "Add the rest as another \(kind.singular.lowercased()).", id: "pdf-pages")
        }
    }

    private func save() {
        guard pageCount > 0, !saving else { return }
        let document = MedicalDocument(kind: kind, source: source, pageCount: pageCount)
        guard let pdf else {
            do {
                finish(document, hash: try DocumentStore.save(pages: pages, for: document.fileID))
            } catch {
                failed(error)
            }
            return
        }
        // A PDF's pages are drawn and written one at a time, off the main thread.
        saving = true
        Task {
            defer { saving = false }
            do {
                finish(document, hash: try await DocumentStore.save(pdf: pdf, for: document.fileID))
            } catch {
                failed(error)
            }
        }
    }

    private func finish(_ document: MedicalDocument, hash: String) {
        document.contentHash = hash
        context.insert(document)
        try? context.save()
        onSaved(document)
        Task { await DocumentProcessor.process(document) }
    }

    private func failed(_ error: any Error) {
        if (error as? DocumentStore.SaveError) == .outOfSpace {
            Toasts.shared.error("Your iPhone is full", "Free up some space, then save again. The pages are still here.")
        } else {
            Toasts.shared.error("Couldn't save the pages", "Nothing was lost. Please try again.")
        }
    }
}

// MARK: - PDF page

/// A PDF page drawn when it shows (at a size for checking, not for reading), so paging through a long report stays light.
private struct PDFPagePicture: View {
    let page: PDFPage
    @State private var picture: UIImage?

    var body: some View {
        Group {
            if let picture {
                Image(uiImage: picture)
                    .resizable()
                    .scaledToFit()
            } else {
                Color.white.opacity(0.6)
                    .aspectRatio(aspect, contentMode: .fit)
            }
        }
        .task(id: ObjectIdentifier(page)) {
            picture = DocumentStore.render(page, maxSide: 1100)
        }
    }

    private var aspect: CGFloat {
        let bounds = page.bounds(for: .mediaBox)
        return bounds.height > 0 ? bounds.width / bounds.height : 0.7
    }
}

// MARK: - Scanner

/// Apple's document camera: edge detection, perspective correction, multiple pages.
struct DocumentScanner: UIViewControllerRepresentable {
    let onFinish: ([UIImage]) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish, onCancel: onCancel) }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency VNDocumentCameraViewControllerDelegate {
        let onFinish: ([UIImage]) -> Void
        let onCancel: () -> Void

        init(onFinish: @escaping ([UIImage]) -> Void, onCancel: @escaping () -> Void) {
            self.onFinish = onFinish
            self.onCancel = onCancel
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onFinish((0..<scan.pageCount).map { scan.imageOfPage(at: $0) })
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onCancel()
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            onCancel()
        }
    }
}

/// Builds its content on the main actor. `PhotosPicker`'s label closure is nonisolated,
/// so main-actor view helpers can't be called from it directly.
private struct MainActorLabel<Content: View>: View {
    let content: @MainActor () -> Content

    var body: some View { content() }
}
