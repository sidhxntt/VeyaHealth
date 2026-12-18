import CryptoKit
import PDFKit
import UIKit

/// Page images for `MedicalDocument`s, kept in Application Support/Documents/<fileID>/:
/// `page-0.jpg`, `page-1.jpg`… plus a small `thumb.jpg` of the first page. A page that came from a PDF also keeps the
/// PDF's own text for that page (`text-0.txt`…), which is exact where reading the picture would guess.
@MainActor
enum DocumentStore {
    /// Pages kept per document: a long lab report whole (the server reads as many).
    nonisolated static let maxPages = 40
    /// A PDF page with less of its own text than this is a scan inside a PDF: its picture is read instead.
    nonisolated static let textLayerMinimum = 40

    /// Saving pages failed: `outOfSpace` when the iPhone is full.
    enum SaveError: Error {
        case outOfSpace, failed
    }

    nonisolated static func folder(for id: UUID) -> URL {
        URL.applicationSupportDirectory
            .appending(path: "Documents", directoryHint: .isDirectory)
            .appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    /// Writes every page (and the thumbnail), or nothing: a save that fails part-way (a full iPhone) removes what
    /// it wrote. Returns the pages' hash (`hash(of:)`).
    @discardableResult
    static func save(pages: [UIImage], for id: UUID) throws(SaveError) -> String {
        let folder = folder(for: id)
        var hasher = SHA256()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (index, page) in pages.enumerated() {
                try write(page, text: nil, index: index, in: folder, hasher: &hasher)
            }
        } catch {
            delete(id)
            throw isOutOfSpace(error) ? .outOfSpace : .failed
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Writes a PDF's pages (at most `maxPages`) as pictures, one at a time so a 40-page report never sits in memory
    /// at once, each with the PDF's own text for that page. Off the main thread: a long PDF takes a moment.
    /// All or nothing, like `save(pages:for:)`. Returns the pages' hash.
    ///
    /// It draws from the open document itself, never from its bytes: a PDF with a password is unlocked only in this
    /// `PDFDocument`, and its `dataRepresentation()` is still the encrypted file, which would read back locked.
    static func save(pdf: PDFDocument, for id: UUID) async throws(SaveError) -> String {
        let folder = folder(for: id)
        // The save draws from its own copy (unlocked as the original is), so it never shares a document with the
        // preview drawing pages on the main thread.
        let copy = PDFCopy(document: pdf.copy() as? PDFDocument ?? pdf)
        let result: Result<String, SaveError> = await Task.detached(priority: .userInitiated) {
            let pdf = copy.document
            guard !pdf.isLocked else { return .failure(.failed) }
            var hasher = SHA256()
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                for index in 0..<min(pdf.pageCount, maxPages) {
                    try autoreleasepool {
                        guard let page = pdfPage(pdf, at: index) else { return }
                        try write(page.picture, text: page.text, index: index, in: folder, hasher: &hasher)
                    }
                }
            } catch {
                try? FileManager.default.removeItem(at: folder)
                return .failure(isOutOfSpace(error) ? .outOfSpace : .failed)
            }
            return .success(hasher.finalize().map { String(format: "%02x", $0) }.joined())
        }.value
        return try result.get()
    }

    /// A PDF from Files, opened: with `password` when it has one. Nil when the bytes aren't a PDF, or the password
    /// doesn't open it (an empty one for a PDF that has a password). The password is only used here, never kept.
    nonisolated static func openPDF(_ data: Data, password: String = "") -> PDFDocument? {
        guard let document = PDFDocument(data: data) else { return nil }
        guard document.isLocked else { return document }
        guard !password.isEmpty, document.unlock(withPassword: password), !document.isLocked else { return nil }
        return document
    }

    /// One page of an open PDF as it's saved: its picture, `maxSide` pixels on the long side, and the PDF's own text.
    nonisolated static func pdfPage(_ pdf: PDFDocument, at index: Int, maxSide: CGFloat = 2000) -> (picture: UIImage, text: String?)? {
        guard !pdf.isLocked, let page = pdf.page(at: index) else { return nil }
        return (render(page, maxSide: maxSide), page.string)
    }

    /// A PDF page as a picture, `maxSide` pixels on its long side.
    nonisolated static func render(_ page: PDFPage, maxSide: CGFloat) -> UIImage {
        let bounds = page.bounds(for: .mediaBox)
        let scale = maxSide / max(bounds.width, bounds.height, 1)
        return page.thumbnail(of: CGSize(width: bounds.width * scale, height: bounds.height * scale), for: .mediaBox)
    }

    /// One page's picture (and the PDF's text for it, when there's enough to read), and page 0's thumbnail.
    private nonisolated static func write(_ page: UIImage, text: String?, index: Int, in folder: URL, hasher: inout SHA256) throws {
        guard let data = downscaled(page, maxSide: 2000).jpegData(compressionQuality: 0.8) else { return }
        try data.write(to: folder.appending(path: "page-\(index).jpg"), options: .atomic)
        hasher.update(data: data)
        if let text, text.trimmingCharacters(in: .whitespacesAndNewlines).count >= textLayerMinimum {
            try Data(text.utf8).write(to: folder.appending(path: "text-\(index).txt"), options: .atomic)
        }
        if index == 0, let thumb = downscaled(page, maxSide: 480).jpegData(compressionQuality: 0.75) {
            try thumb.write(to: folder.appending(path: "thumb.jpg"), options: .atomic)
        }
    }

    /// Saves one page fetched from the server as it came (a new iPhone): each page on its own, so one that's
    /// missing doesn't keep the others away. Page 0 also makes the thumbnail.
    @discardableResult
    static func save(page data: Data, index: Int, for id: UUID) -> Bool {
        let folder = folder(for: id)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: folder.appending(path: "page-\(index).jpg"), options: .atomic)
            if index == 0, let image = UIImage(data: data),
               let thumb = downscaled(image, maxSide: 480).jpegData(compressionQuality: 0.75) {
                try thumb.write(to: folder.appending(path: "thumb.jpg"), options: .atomic)
            }
            return true
        } catch {
            return false
        }
    }

    static func pageData(for id: UUID, count: Int) -> [Data] {
        (0..<count).compactMap { try? Data(contentsOf: folder(for: id).appending(path: "page-\($0).jpg")) }
    }

    static func pageData(for id: UUID, index: Int) -> Data? {
        try? Data(contentsOf: folder(for: id).appending(path: "page-\(index).jpg"))
    }

    /// The PDF's own text for a page, when the page came from a PDF that had it.
    static func pageText(for id: UUID, index: Int) -> String? {
        try? String(contentsOf: folder(for: id).appending(path: "text-\(index).txt"), encoding: .utf8)
    }

    static func pageTexts(for id: UUID, count: Int) -> [String?] {
        (0..<count).map { pageText(for: id, index: $0) }
    }

    static func hasPage(for id: UUID, index: Int) -> Bool {
        FileManager.default.fileExists(atPath: folder(for: id).appending(path: "page-\(index).jpg").path(percentEncoded: false))
    }

    static func page(for id: UUID, index: Int) -> UIImage? {
        UIImage(contentsOfFile: folder(for: id).appending(path: "page-\(index).jpg").path(percentEncoded: false))
    }

    static func thumbnail(for id: UUID) -> UIImage? {
        UIImage(contentsOfFile: folder(for: id).appending(path: "thumb.jpg").path(percentEncoded: false))
    }

    static func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: folder(for: id))
    }

    /// SHA-256 over the pages in order: the same file added twice gives the same hash.
    nonisolated static func hash(of pages: [Data]) -> String {
        var hasher = SHA256()
        for page in pages { hasher.update(data: page) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// A PDF handed to the background save. Unchecked: it's the save's own copy, which nothing else touches.
    private struct PDFCopy: @unchecked Sendable {
        let document: PDFDocument
    }

    private nonisolated static func isOutOfSpace(_ error: Error) -> Bool {
        let error = error as NSError
        return (error.domain == NSCocoaErrorDomain && error.code == NSFileWriteOutOfSpaceError)
            || (error.domain == NSPOSIXErrorDomain && error.code == Int(ENOSPC))
    }

    private nonisolated static func downscaled(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let side = max(image.size.width, image.size.height)
        guard side > maxSide else { return image }
        let scale = maxSide / side
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
