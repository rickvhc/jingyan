import Darwin
import Foundation

public struct PersonalLibraryBridge: Sendable {
    private let home: URL
    private let executable: URL
    private let script: URL
    private let timeout: TimeInterval
    private let grace: TimeInterval
    private static let inputLimit = 1_048_576
    private static let outputLimit = 40 * 1_048_576

    public init(home: URL, executable: URL, script: URL, timeout: TimeInterval = 300,
                grace: TimeInterval = 120) {
        self.home = home.standardizedFileURL
        self.executable = executable
        self.script = script
        self.timeout = timeout
        self.grace = grace
    }

    public init(home: URL, bundle: Bundle = .main) {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if let python = environment["JINGYAN_DEBUG_PYTHON"], let bridge = environment["JINGYAN_DEBUG_BRIDGE"],
           python.hasPrefix("/"), bridge.hasPrefix("/") {
            self.init(home: home, executable: URL(fileURLWithPath: python), script: URL(fileURLWithPath: bridge))
            return
        }
        #endif
        #if arch(arm64)
        let architecture = "arm64"
        #else
        let architecture = "x86_64"
        #endif
        let contents = bundle.bundleURL.appendingPathComponent("Contents")
        self.init(home: home,
                  executable: contents.appendingPathComponent("Frameworks/Python/\(architecture)/bin/python3.12"),
                  script: contents.appendingPathComponent("Resources/jingyan/scripts/jingyan_bridge.py"))
    }

    public func call<Result: Decodable & Sendable>(
        _ operation: String, _ arguments: [String: PersonalLibraryArgument] = [:]
    ) async throws -> Result {
        try Task.checkCancellation()
        let request = try JSONEncoder().encode(Request(home: home.path, operation: operation,
                                                       arguments: arguments))
        let data = try await Task.detached(priority: .userInitiated) { try execute(request) }.value
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let envelope = try? decoder.decode(Envelope<Result>.self, from: data), envelope.version == 1 else {
            throw PersonalLibraryFailure("bridge_response")
        }
        if envelope.ok, let result = envelope.result, envelope.error == nil { return result }
        if !envelope.ok, envelope.result == nil, let error = envelope.error { throw error }
        throw PersonalLibraryFailure("bridge_response")
    }

    private struct Request: Encodable {
        let version = 1
        let home: String
        let operation: String
        let arguments: [String: PersonalLibraryArgument]
    }

    private struct Envelope<Result: Decodable>: Decodable {
        let version: Int
        let ok: Bool
        let result: Result?
        let error: PersonalLibraryFailure?
    }

    private func execute(_ request: Data) throws -> Data {
        let files = FileManager.default
        guard files.isExecutableFile(atPath: executable.path), files.isReadableFile(atPath: script.path) else {
            throw PersonalLibraryFailure("bridge_missing")
        }
        guard request.count <= Self.inputLimit else { throw PersonalLibraryFailure("bridge_request") }
        let directory = files.temporaryDirectory.appendingPathComponent("jingyan-bridge-\(UUID().uuidString)")
        do {
            try files.createDirectory(at: directory, withIntermediateDirectories: false,
                                      attributes: [.posixPermissions: 0o700])
            defer { try? files.removeItem(at: directory) }
            let input = directory.appendingPathComponent("input")
            let output = directory.appendingPathComponent("output")
            try request.write(to: input)
            try Data().write(to: output)
            let inputHandle = try FileHandle(forReadingFrom: input)
            defer { try? inputHandle.close() }
            let outputHandle = try FileHandle(forWritingTo: output)
            defer { try? outputHandle.close() }
            let process = Process()
            process.executableURL = executable
            process.arguments = ["-I", "-S", "-B", script.path]
            process.currentDirectoryURL = directory
            let allowed = ["HOME", "USER", "LOGNAME", "PATH", "TMPDIR", "LANG", "LC_ALL", "LC_CTYPE",
                           "XDG_CONFIG_HOME", "SSH_AUTH_SOCK"]
            process.environment = ProcessInfo.processInfo.environment.filter { allowed.contains($0.key) }
            process.standardInput = inputHandle
            process.standardOutput = outputHandle
            process.standardError = FileHandle.nullDevice
            let finished = DispatchSemaphore(value: 0)
            process.terminationHandler = { _ in finished.signal() }
            try process.run()
            let deadline = ProcessInfo.processInfo.systemUptime + timeout
            var stopDeadline: TimeInterval?
            while finished.wait(timeout: .now() + .milliseconds(30)) == .timedOut {
                let oversized = ((try? outputHandle.offset()) ?? 0) > UInt64(Self.outputLimit)
                let now = ProcessInfo.processInfo.systemUptime
                if oversized || stopDeadline.map({ now >= $0 }) == true {
                    if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                    _ = finished.wait(timeout: .now() + .seconds(1))
                    throw PersonalLibraryFailure(oversized ? "bridge_response" : "bridge_timeout")
                }
                if stopDeadline == nil, now >= deadline {
                    stopDeadline = now + grace
                    if process.isRunning { kill(process.processIdentifier, SIGTERM) }
                }
            }
            let reader = try FileHandle(forReadingFrom: output)
            defer { try? reader.close() }
            guard process.terminationStatus == 0 else {
                throw PersonalLibraryFailure(stopDeadline == nil ? "bridge_response" : "bridge_timeout")
            }
            guard let data = try reader.read(upToCount: Self.outputLimit + 1),
                  data.count <= Self.outputLimit else {
                throw PersonalLibraryFailure("bridge_response")
            }
            return data
        } catch let failure as PersonalLibraryFailure {
            throw failure
        } catch {
            throw PersonalLibraryFailure("bridge_launch")
        }
    }
}
