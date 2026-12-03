import CryptoKit
import Foundation

public final class ReleaseUpdateService: @unchecked Sendable {
    private let configuration: URLSessionConfiguration

    public init(configuration: URLSessionConfiguration = .ephemeral) {
        self.configuration = configuration.copy() as! URLSessionConfiguration
    }

    public func check(currentVersion: String) async throws -> ReleaseUpdate? {
        let url = URL(string: "https://api.github.com/repos/rickvhc/jingyan/releases/latest")!
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Jingyan-update-checker", forHTTPHeaderField: "User-Agent")
        let transfer = ReleaseTransfer(configuration: configuration, maximumSize: 2_097_152,
                                       file: nil, api: true, progress: { _ in })
        let data = try await transfer.run(request)
        return try ReleaseUpdate.available(data: data, currentVersion: currentVersion)
    }

    public func download(_ asset: ReleaseAsset, directory: URL,
                         progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        try Task.checkCancellation()
        guard ReleaseURLPolicy.asset(asset.url), asset.url.lastPathComponent == asset.name,
              asset.size > 0, directory.isFileURL else { throw ReleaseUpdateError.unsafeURL }
        let manager = FileManager.default
        var temporary: URL?
        do {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            let values = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else {
                throw ReleaseUpdateError.fileOperation
            }
            let file = directory.appendingPathComponent(".jingyan-download-\(UUID().uuidString)")
            temporary = file
            guard manager.createFile(atPath: file.path, contents: nil) else {
                throw ReleaseUpdateError.fileOperation
            }
            let transfer = ReleaseTransfer(configuration: configuration, maximumSize: asset.size,
                                           file: file, api: false, progress: progress)
            _ = try await transfer.run(URLRequest(url: asset.url))
            try Task.checkCancellation()
            try verify(file, asset: asset)
            // Preserve Gatekeeper's downloaded-file handling even if URLSession did not attach metadata.
            try (file as NSURL).setResourceValue(
                ["LSQuarantineAgentName": "Jingyan", "LSQuarantineType": "LSQuarantineTypeWebDownload",
                 "LSQuarantineTimeStamp": Date(), "LSQuarantineOriginURL": asset.url,
                 "LSQuarantineDataURL": asset.url], forKey: .quarantinePropertiesKey
            )
            try Task.checkCancellation()
            var suffix = 0
            while true {
                let name = suffix == 0 ? asset.name
                    : String(asset.name.dropLast(4)) + " (\(suffix)).dmg"
                let destination = directory.appendingPathComponent(name)
                do {
                    // FileManager move deliberately has no replacing option, including in a race.
                    try manager.moveItem(at: file, to: destination)
                    return destination
                } catch {
                    guard manager.fileExists(atPath: destination.path), suffix < 10_000 else { throw error }
                    suffix += 1
                }
            }
        } catch {
            if let temporary { try? manager.removeItem(at: temporary) }
            if error is CancellationError { throw error }
            if let error = error as? ReleaseUpdateError { throw error }
            if (error as NSError).code == NSURLErrorCancelled { throw CancellationError() }
            throw ReleaseUpdateError.fileOperation
        }
    }

    private func verify(_ file: URL, asset: ReleaseAsset) throws {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        var size: Int64 = 0
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            try Task.checkCancellation()
            size += Int64(chunk.count)
            guard size <= asset.size else { throw ReleaseUpdateError.sizeMismatch }
            hash.update(data: chunk)
        }
        guard size == asset.size else { throw ReleaseUpdateError.sizeMismatch }
        if let digest = asset.digest {
            let actual = hash.finalize().map { String(format: "%02x", $0) }.joined()
            guard digest.lowercased() == "sha256:" + actual else { throw ReleaseUpdateError.digestMismatch }
        }
    }
}
