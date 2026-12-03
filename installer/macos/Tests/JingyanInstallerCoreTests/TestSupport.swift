import Foundation

func personalCheckout(in home: URL) throws -> URL {
    let checkout = home.appendingPathComponent(".jingyan/.library", isDirectory: true)
    try FileManager.default.createDirectory(at: checkout.appendingPathComponent(".git"), withIntermediateDirectories: true)
    return checkout
}

final class TemporaryDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jingyan-installer-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}

let requiredRuntimeFiles: [String: String] = [
    "SKILL.md": "---\nname: jingyan\ndescription: Use when testing.\n---\n# Jingyan\n",
    "CAPTURE.md": "# Capture\n",
    "INSTALL.md": "# Install\n",
    "agents/openai.yaml": "interface:\n  display_name: Jingyan\n",
    "scripts/jingyan.py": "print(\"jingyan\")\n",
]

@discardableResult
func makeRuntime(in parent: URL) throws -> URL {
    let root = parent.appendingPathComponent("jingyan", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    for (relativePath, contents) in requiredRuntimeFiles {
        let file = root.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(contents.utf8).write(to: file)
    }
    return root
}

func relativePath(of file: URL, from root: URL) -> String {
    String(file.path.dropFirst(root.path.count + 1))
}

extension URL {
    var exists: Bool {
        FileManager.default.fileExists(atPath: path)
    }

    var isFile: Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
            && !isDirectory.boolValue
    }
}

func createZip(from directory: URL, at archive: URL) throws {
    try runDitto(["-c", "-k", "--norsrc", directory.path, archive.path])
}

func extractZip(_ archive: URL, to directory: URL) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try runDitto(["-x", "-k", "--norsrc", archive.path, directory.path])
}

private func runDitto(_ arguments: [String]) throws {
    let process = Process()
    let errorPipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    process.arguments = arguments
    process.standardError = errorPipe
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
        let message = String(data: data, encoding: .utf8) ?? "ditto failed"
        throw NSError(
            domain: "JingyanTests",
            code: Int(process.terminationStatus),
            userInfo: [NSLocalizedDescriptionKey: message]
        )
    }
}
