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
                centerSymbol: pages.isEmpty ? "doc.viewfinder" : "checkmark",
                centerLabel: pages.isEmpty ? "Scan" : "Save",
                onRecords: onRecords,
                onUpload: { pages.isEmpty ? startScan() : save() },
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
        .onChange(of: photoItems) { _, items in
            Task { await loadPhotos(items) }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.light)
        .enableInjection()
    }

    // MARK: Frame

    @ViewBuilder private var frame: some View {
        if pages.isEmpty {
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
                ForEach(pages.indices, id: \.self) { index in
                    Image(uiImage: pages[index])
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .shadow(color: (photoTheme?.deep ?? Theme.ink).opacity(0.12), radius: 10, y: 6)
                        .padding(.horizontal, 36)
                        .padding(.vertical, 22)
                        .tag(index)
                        .accessibilityLabel("Page \(index + 1) of \(pages.count)")
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(maxHeight: .infinity)
            .adaptiveGlass(radius: 28, shadow: false)
            .overlay(alignment: .topLeading) {
                Text("\(pageIndex + 1) of \(pages.count)")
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
                    withAnimation { pages = []; pageIndex = 0; message = nil }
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

        if url.pathExtension.lowercased() == "pdf", let pdf = PDFDocument(url: url) {
            let images = (0..<min(pdf.pageCount, 10)).compactMap { index -> UIImage? in
                guard let page = pdf.page(at: index) else { return nil }
                let bounds = page.bounds(for: .mediaBox)
                let scale = 2000 / max(bounds.width, bounds.height)
                return page.thumbnail(of: CGSize(width: bounds.width * scale, height: bounds.height * scale), for: .mediaBox)
            }
            use(images, from: .files)
            if pdf.pageCount > 10 {
                Toasts.shared.warning("Only the first 10 pages were added", "Add the rest as another \(kind.singular.lowercased()).", id: "pdf-pages")
            }
        } else if let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
            use([image], from: .files)
        } else {
            Toasts.shared.error("That file couldn't be opened", "Try a PDF or an image.")
        }
    }

    private func save() {
        guard !pages.isEmpty else { return }
        let document = MedicalDocument(kind: kind, source: source, pageCount: pages.count)
        do {
            document.contentHash = try DocumentStore.save(pages: pages, for: document.fileID)
        } catch .outOfSpace {
            Toasts.shared.error("Your iPhone is full", "Free up some space, then save again. The pages are still here.")
            return
        } catch {
            Toasts.shared.error("Couldn't save the pages", "Nothing was lost. Please try again.")
            return
        }
        context.insert(document)
        try? context.save()
        onSaved(document)
        Task { await DocumentProcessor.process(document) }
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
