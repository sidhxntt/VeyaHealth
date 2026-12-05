import CryptoKit
import UIKit

/// Page images for `MedicalDocument`s, kept in Application Support/Documents/<fileID>/:
/// `page-0.jpg`, `page-1.jpg`… plus a small `thumb.jpg` of the first page.
@MainActor
enum DocumentStore {
    /// Saving pages failed: `outOfSpace` when the iPhone is full.
    enum SaveError: Error {
        case outOfSpace, failed
    }

    static func folder(for id: UUID) -> URL {
        URL.applicationSupportDirectory
            .appending(path: "Documents", directoryHint: .isDirectory)
            .appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    /// Writes every page (and the thumbnail), or nothing: a save that fails part-way (a full iPhone) removes what
    /// it wrote. Returns the pages' hash (`hash(of:)`).
    @discardableResult
    static func save(pages: [UIImage], for id: UUID) throws(SaveError) -> String {
        let folder = folder(for: id)
        var written: [Data] = []
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (index, page) in pages.enumerated() {
                guard let data = downscaled(page, maxSide: 2000).jpegData(compressionQuality: 0.8) else { continue }
                try data.write(to: folder.appending(path: "page-\(index).jpg"), options: .atomic)
                written.append(data)
            }
            if let first = pages.first, let thumb = downscaled(first, maxSide: 480).jpegData(compressionQuality: 0.75) {
                try thumb.write(to: folder.appending(path: "thumb.jpg"), options: .atomic)
            }
        } catch {
            delete(id)
            throw isOutOfSpace(error) ? .outOfSpace : .failed
        }
        return hash(of: written)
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

    private static func isOutOfSpace(_ error: Error) -> Bool {
        let error = error as NSError
        return (error.domain == NSCocoaErrorDomain && error.code == NSFileWriteOutOfSpaceError)
            || (error.domain == NSPOSIXErrorDomain && error.code == Int(ENOSPC))
    }

    private static func downscaled(_ image: UIImage, maxSide: CGFloat) -> UIImage {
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
