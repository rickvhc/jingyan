import CoreFoundation
import Darwin
import Foundation

struct InstallationRegistry {
    private let url: URL
    private var document: [String: Any]

    init(url: URL) throws {
        self.url = url.standardizedFileURL
        let kind = try pathKind(at: self.url)
        guard kind != .symbolicLink else {
            throw InstallerError.invalidRegistry(
                "registry cannot be a symbolic link: \(self.url.path)"
            )
        }
        if kind == .missing {
            self.document = ["version": 1, "installations": []]
            return
        }
        guard kind == .regularFile else {
            throw InstallerError.invalidRegistry(
                "registry must be a regular file: \(self.url.path)"
            )
        }

        do {
            let data = try Data(contentsOf: self.url)
            guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw InstallerError.invalidRegistry(
                    "registry root must be an object: \(self.url.path)"
                )
            }
            try Self.validate(document: object, url: self.url)
            self.document = object
        } catch let error as InstallerError {
            throw error
        } catch {
            throw InstallerError.invalidRegistry(
                "cannot read \(self.url.path): \(error.localizedDescription)"
            )
        }
    }

    mutating func upsert(record: [String: Any]) throws {
        guard let target = record["target"] as? String else {
            throw InstallerError.invalidRegistry("new installation record has no target")
        }
        let canonicalTarget = Self.canonicalPath(target)
        guard let records = document["installations"] as? [[String: Any]] else {
            throw InstallerError.invalidRegistry("installations must be an array")
        }

        var updated: [[String: Any]] = []
        var replacement = record
        for existing in records {
            guard let existingTarget = existing["target"] as? String else {
                throw InstallerError.invalidRegistry("installation record has no target")
            }
            if Self.canonicalPath(existingTarget) == canonicalTarget {
                for (key, value) in existing where replacement[key] == nil {
                    replacement[key] = value
                }
            } else {
                updated.append(existing)
            }
        }
        updated.append(replacement)
        document["installations"] = updated
    }

    func writeAtomically() throws {
        let fileManager = FileManager.default
        let parent = url.deletingLastPathComponent()
        let temporary = parent.appendingPathComponent(
            ".\(url.lastPathComponent).\(UUID().uuidString).tmp"
        )
        do {
            try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
            let data = try JSONSerialization.data(
                withJSONObject: document,
                options: [.prettyPrinted, .sortedKeys]
            ) + Data([0x0A])
            guard fileManager.createFile(atPath: temporary.path, contents: nil) else {
                throw InstallerError.fileOperation(
                    "cannot create temporary registry: \(temporary.path)"
                )
            }
            let handle = try FileHandle(forWritingTo: temporary)
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()

            let result = temporary.path.withCString { source in
                url.path.withCString { destination in
                    Darwin.rename(source, destination)
                }
            }
            guard result == 0 else {
                throw InstallerError.fileOperation(
                    "cannot publish registry: \(String(cString: strerror(errno)))"
                )
            }
        } catch let error as InstallerError {
            try? fileManager.removeItem(at: temporary)
            throw error
        } catch {
            try? fileManager.removeItem(at: temporary)
            throw InstallerError.fileOperation(
                "cannot write registry \(url.path): \(error.localizedDescription)"
            )
        }
    }

    private static func validate(document: [String: Any], url: URL) throws {
        guard let version = document["version"] as? NSNumber,
              CFGetTypeID(version) != CFBooleanGetTypeID(),
              version.intValue == 1,
              version.doubleValue == 1 else {
            throw InstallerError.invalidRegistry("unsupported registry version: \(url.path)")
        }
        guard let records = document["installations"] as? [[String: Any]] else {
            throw InstallerError.invalidRegistry("installations must be an array: \(url.path)")
        }
        for record in records where record["target"] as? String == nil {
            throw InstallerError.invalidRegistry(
                "installation record has an invalid target: \(url.path)"
            )
        }
    }

    private static func canonicalPath(_ path: String) -> String {
        URL(fileURLWithPath: path)
            .standardizedFileURL
            .resolvingSymlinksInPath()
            .path
    }
}
