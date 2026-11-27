import UIKit

/// Page images for `MedicalDocument`s, kept in Application Support/Documents/<fileID>/:
/// `page-0.jpg`, `page-1.jpg`… plus a small `thumb.jpg` of the first page.
@MainActor
enum DocumentStore {
    static func folder(for id: UUID) -> URL {
        URL.applicationSupportDirectory
            .appending(path: "Documents", directoryHint: .isDirectory)
            .appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    static func save(pages: [UIImage], for id: UUID) throws {
        let folder = folder(for: id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, page) in pages.enumerated() {
            guard let data = downscaled(page, maxSide: 2000).jpegData(compressionQuality: 0.8) else { continue }
            try data.write(to: folder.appending(path: "page-\(index).jpg"), options: .atomic)
        }
        if let first = pages.first, let thumb = downscaled(first, maxSide: 480).jpegData(compressionQuality: 0.75) {
            try thumb.write(to: folder.appending(path: "thumb.jpg"), options: .atomic)
        }
    }

    static func pageData(for id: UUID, count: Int) -> [Data] {
        (0..<count).compactMap { try? Data(contentsOf: folder(for: id).appending(path: "page-\($0).jpg")) }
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
