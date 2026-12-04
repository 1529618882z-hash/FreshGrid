import Foundation
import UIKit

struct MediaFileStore: Sendable {
    static let shared = MediaFileStore()

    private let subdirectoryName = "Media"

    private func mediaDirectoryURL() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let dir = base.appendingPathComponent(subdirectoryName, isDirectory: true)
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
        guard let data = loadData(named: fileName) else { return nil }
        return UIImage(data: data)
    }

    func deleteFile(named fileName: String?) {
        guard let fileName, !fileName.isEmpty else { return }
        guard let dir = try? mediaDirectoryURL() else { return }
        let url = dir.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: url)
    }
}
