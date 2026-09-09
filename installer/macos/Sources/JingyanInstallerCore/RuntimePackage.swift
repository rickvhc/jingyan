import CryptoKit
import Foundation

public struct RuntimePackage: Sendable {
    private static let requiredFiles: Set<String> = [
        "CAPTURE.md",
        "INSTALL.md",
        "SKILL.md",
        "agents/openai.yaml",
        "scripts/jingyan.py",
    ]

    public let url: URL
    public let files: [URL]
    public let hash: String

    public init(url: URL) throws {
        let root = url.standardizedFileURL
        try Self.validateRoot(root)
        let files = try Self.collectFiles(root: root)
        let relativePaths = Set(files.map { Self.relativePath(of: $0, from: root) })
        let missing = Self.requiredFiles.subtracting(relativePaths)
        guard missing.isEmpty else {
            throw InstallerError.invalidRuntime(
                "missing required files: \(missing.sorted().joined(separator: ", "))"
            )
        }
        try Self.validateManifest(root.appendingPathComponent("SKILL.md"))

        self.url = root
        self.files = files
        self.hash = try Self.hash(files: files, root: root)
    }

    public func copy(to destination: URL) throws {
        let fileManager = FileManager.default
        let target = destination.standardizedFileURL
        guard !fileManager.fileExists(atPath: target.path) else {
            throw InstallerError.invalidTarget("destination already exists: \(target.path)")
        }
        do {
            try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
            for sourceFile in files {
                let relative = Self.relativePath(of: sourceFile, from: url)
                let targetFile = target.appendingPathComponent(relative)
                try fileManager.createDirectory(
                    at: targetFile.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try fileManager.copyItem(at: sourceFile, to: targetFile)
            }
        } catch {
            try? fileManager.removeItem(at: target)
            if let installerError = error as? InstallerError {
                throw installerError
            }
            throw InstallerError.fileOperation(
                "cannot copy runtime to \(target.path): \(error.localizedDescription)"
            )
        }
    }

    private static func validateRoot(_ root: URL) throws {
        let values: URLResourceValues
        do {
            values = try root.resourceValues(forKeys: [
                .isDirectoryKey,
                .isSymbolicLinkKey,
            ])
        } catch {
            throw InstallerError.invalidRuntime("cannot inspect \(root.path)")
        }
        guard values.isSymbolicLink != true, values.isDirectory == true else {
            throw InstallerError.invalidRuntime("runtime root must be a real directory")
        }
        let skill = root.appendingPathComponent("SKILL.md")
        let jingyan = root.appendingPathComponent("JINGYAN.md")
        let hasSkill = FileManager.default.fileExists(atPath: skill.path)
        let hasJingyan = FileManager.default.fileExists(atPath: jingyan.path)
        guard hasSkill != hasJingyan, hasSkill else {
            throw InstallerError.invalidRuntime("runtime must contain exactly one SKILL.md entrypoint")
        }
    }

    private static func collectFiles(root: URL) throws -> [URL] {
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey,
            .isRegularFileKey,
            .isSymbolicLinkKey,
        ]
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: Array(keys),
            options: [],
            errorHandler: { _, _ in false }
        ) else {
            throw InstallerError.invalidRuntime("cannot enumerate \(root.path)")
        }

        var files: [URL] = []
        while let item = enumerator.nextObject() as? URL {
            let name = item.lastPathComponent
            let values: URLResourceValues
            do {
                values = try item.resourceValues(forKeys: keys)
            } catch {
                throw InstallerError.invalidRuntime("cannot inspect \(item.path)")
            }
            if values.isSymbolicLink == true {
                throw InstallerError.invalidRuntime("symbolic links are not allowed: \(item.path)")
            }
            if values.isDirectory == true {
                if name == ".git" || name == "__pycache__" {
                    enumerator.skipDescendants()
                }
                continue
            }
            if name == ".DS_Store" || item.pathExtension == "pyc" || item.pathExtension == "pyo" {
                continue
            }
            guard values.isRegularFile == true else {
                throw InstallerError.invalidRuntime("unsupported file type: \(item.path)")
            }
            files.append(item.standardizedFileURL)
        }
        return files.sorted {
            relativePath(of: $0, from: root) < relativePath(of: $1, from: root)
        }
    }

    private static func validateManifest(_ manifest: URL) throws {
        let text: String
        do {
            text = try String(contentsOf: manifest, encoding: .utf8)
        } catch {
            throw InstallerError.invalidRuntime("cannot read SKILL.md as UTF-8")
        }
        let lines = text.components(separatedBy: .newlines)
        guard lines.first == "---",
              let closingIndex = lines.dropFirst().firstIndex(of: "---") else {
            throw InstallerError.invalidRuntime("SKILL.md has invalid frontmatter")
        }

        var values: [String: String] = [:]
        for line in lines[1..<closingIndex] {
            guard !line.isEmpty, line.first?.isWhitespace != true,
                  let separator = line.firstIndex(of: ":") else {
                continue
            }
            let key = line[..<separator].trimmingCharacters(in: .whitespaces)
            var value = line[line.index(after: separator)...]
                .trimmingCharacters(in: .whitespaces)
            if value.count >= 2,
               let first = value.first,
               (first == "\"" || first == "'"),
               value.last == first {
                value.removeFirst()
                value.removeLast()
            }
            values[key] = value
        }
        guard values["name"] == "jingyan",
              let description = values["description"],
              !description.isEmpty else {
            throw InstallerError.invalidRuntime(
                "SKILL.md must define name jingyan and a description"
            )
        }
    }

    private static func hash(files: [URL], root: URL) throws -> String {
        var hasher = SHA256()
        let separator = Data([0])
        for file in files {
            let relative = relativePath(of: file, from: root)
            hasher.update(data: Data(relative.utf8))
            hasher.update(data: separator)
            do {
                let handle = try FileHandle(forReadingFrom: file)
                defer { try? handle.close() }
                while let data = try handle.read(upToCount: 1_048_576), !data.isEmpty {
                    hasher.update(data: data)
                }
            } catch {
                throw InstallerError.invalidRuntime("cannot hash \(file.path)")
            }
            hasher.update(data: separator)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func relativePath(of file: URL, from root: URL) -> String {
        let rootPath = root.standardizedFileURL.path
        let filePath = file.standardizedFileURL.path
        guard filePath.hasPrefix(rootPath + "/") else {
            return file.lastPathComponent
        }
        return String(filePath.dropFirst(rootPath.count + 1))
    }
}
