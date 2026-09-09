import Foundation

enum ZipArchiveTool {
    static func create(fromContentsOf directory: URL, at archive: URL) throws {
        try runDitto([
            "-c",
            "-k",
            "--norsrc",
            directory.path,
            archive.path,
        ])
    }

    static func extract(_ archive: URL, to directory: URL) throws {
        try runDitto([
            "-x",
            "-k",
            "--norsrc",
            archive.path,
            directory.path,
        ])
    }

    private static func runDitto(_ arguments: [String]) throws {
        let process = Process()
        let errorPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errorPipe

        do {
            try process.run()
            let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationReason == .exit, process.terminationStatus == 0 else {
                let details = String(data: errorData, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let message = details.flatMap { $0.isEmpty ? nil : $0 } ?? "ditto failed"
                throw JingyanLibraryError.fileOperation(
                    message
                )
            }
        } catch let error as JingyanLibraryError {
            throw error
        } catch {
            throw JingyanLibraryError.fileOperation(error.localizedDescription)
        }
    }
}
