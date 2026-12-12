import Foundation
import UIKit

/// Thread-safe wrapper around NSCache for decoded ingredient cover images.
private final class DecodedImageCache: @unchecked Sendable {
    private let cache: NSCache<NSString, UIImage>

    init(countLimit: Int = 120, totalCostLimitBytes: Int = 48 * 1024 * 1024) {
        let storage = NSCache<NSString, UIImage>()
        storage.countLimit = countLimit
        storage.totalCostLimit = totalCostLimitBytes
        self.cache = storage
    }

    func image(forKey key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func setImage(_ image: UIImage, forKey key: String) {
        let cost: Int
        if let cg = image.cgImage {
            cost = cg.bytesPerRow * cg.height
        } else {
            cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        }
        cache.setObject(image, forKey: key as NSString, cost: max(1, cost))
    }

    func removeImage(forKey key: String) {
        cache.removeObject(forKey: key as NSString)
    }
}

struct MediaFileStore: Sendable {
    static let shared = MediaFileStore()

    private static let memoryCache = DecodedImageCache()
    private static let resolvedMediaDirectory: URL? = {
        guard let base = try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) else { return nil }
        let dir = base.appendingPathComponent("Media", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }()

    private func mediaDirectoryURL() throws -> URL {
        if let cached = Self.resolvedMediaDirectory {
            return cached
        }
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let dir = base.appendingPathComponent("Media", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    func saveImageData(_ data: Data, fileExtension: String = "png") throws -> String {
        let safeExt = fileExtension.lowercased() == "jpg" ? "jpg" : "png"
        let fileName = "\(UUID().uuidString).\(safeExt)"
        let url = try mediaDirectoryURL().appendingPathComponent(fileName)
        try data.write(to: url, options: [.atomic])
        if let decoded = UIImage(data: data) {
            Self.memoryCache.setImage(decoded, forKey: fileName)
        }
        return fileName
    }

    func replaceImageData(_ data: Data, oldFileName: String?, fileExtension: String = "png") throws -> String {
        let newName = try saveImageData(data, fileExtension: fileExtension)
        if let oldFileName, !oldFileName.isEmpty {
            deleteFile(named: oldFileName)
        }
        return newName
    }

    func loadData(named fileName: String?) -> Data? {
        guard let fileName, !fileName.isEmpty else { return nil }
        guard let dir = try? mediaDirectoryURL() else { return nil }
        let url = dir.appendingPathComponent(fileName)
        return try? Data(contentsOf: url)
    }

    func loadUIImage(named fileName: String?) -> UIImage? {
        guard let fileName, !fileName.isEmpty else { return nil }
        if let cached = Self.memoryCache.image(forKey: fileName) {
            return cached
        }
        guard let data = loadData(named: fileName),
              let image = UIImage(data: data) else {
            return nil
        }
        let ready = image.preparingForDisplay() ?? image
        Self.memoryCache.setImage(ready, forKey: fileName)
        return ready
    }

    func saveExactFileData(_ data: Data, fileName: String) throws {
        let safeName = (fileName as NSString).lastPathComponent
        guard !safeName.isEmpty else { return }
        let url = try mediaDirectoryURL().appendingPathComponent(safeName)
        try data.write(to: url, options: [.atomic])
        if let decoded = UIImage(data: data) {
            Self.memoryCache.setImage(decoded, forKey: safeName)
        }
    }

    func fileExists(named fileName: String?) -> Bool {
        guard let fileName, !fileName.isEmpty,
              let dir = try? mediaDirectoryURL() else { return false }
        let safeName = (fileName as NSString).lastPathComponent
        return FileManager.default.fileExists(atPath: dir.appendingPathComponent(safeName).path)
    }

    /// Produces a <= 340KB payload suitable for Cloudflare D1 media_blobs sync.
    func compressedUploadPayload(named fileName: String, maxDimension: CGFloat = 640, maxBytes: Int = 340_000) -> (data: Data, contentType: String)? {
        guard let raw = loadData(named: fileName) else { return nil }
        let lower = fileName.lowercased()
        let rawMime = lower.hasSuffix(".webp") ? "image/webp" : (lower.hasSuffix(".png") ? "image/png" : "image/jpeg")
        if raw.count <= maxBytes {
            return (raw, rawMime)
        }
        guard let image = UIImage(data: raw) else { return nil }
        let longest = max(image.size.width, image.size.height)
        let scale = longest > maxDimension ? (maxDimension / longest) : 1.0
        let targetSize = CGSize(
            width: max(1, (image.size.width * scale).rounded()),
            height: max(1, (image.size.height * scale).rounded())
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = !lower.hasSuffix(".png")
        let resized = UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        if lower.hasSuffix(".png"), let pngData = resized.pngData(), pngData.count <= maxBytes {
            return (pngData, "image/png")
        }
        for quality in [CGFloat(0.8), 0.65, 0.5, 0.38] {
            if let jpeg = resized.jpegData(compressionQuality: quality), jpeg.count <= maxBytes {
                return (jpeg, "image/jpeg")
            }
        }
        if let jpeg = resized.jpegData(compressionQuality: 0.3) {
            return (jpeg, "image/jpeg")
        }
        return nil
    }

    func deleteFile(named fileName: String?) {
        guard let fileName, !fileName.isEmpty else { return }
        Self.memoryCache.removeImage(forKey: fileName)
        guard let dir = try? mediaDirectoryURL() else { return }
        let url = dir.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: url)
    }
}
