import Foundation
import XCTest
@testable import JingyanInstallerCore

final class PersonalLibraryBridgeTests: XCTestCase {
    func testRealCoreInspectsAndSetsUpOnlyTheRequestedHome() async throws {
        let environment = ProcessInfo.processInfo.environment
        let executable = try XCTUnwrap(environment["JINGYAN_TEST_PYTHON"] ??
            ["/usr/local/bin/python3", "/opt/homebrew/bin/python3", "/usr/bin/python3"]
                .first(where: FileManager.default.isExecutableFile(atPath:)))
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: home) }
        let bridge = PersonalLibraryBridge(home: home, executable: URL(fileURLWithPath: executable),
            script: root.appendingPathComponent("scripts/jingyan_bridge.py"))
        let before: PersonalLibrarySnapshot = try await bridge.call("inspect")
        XCTAssertTrue(before.setupNeeded)
        XCTAssertFalse(FileManager.default.fileExists(atPath: before.checkout))
        let after: PersonalLibrarySnapshot = try await bridge.call("setup")
        XCTAssertFalse(after.setupNeeded)
        XCTAssertTrue(after.policies.checkOnStartup)
        XCTAssertFalse(after.policies.autoUpdate)
        XCTAssertFalse(after.policies.autoPush)
        XCTAssertTrue(FileManager.default.fileExists(atPath: after.checkout + "/.git"))
        XCTAssertEqual(URL(fileURLWithPath: after.checkout).resolvingSymlinksInPath(),
                       home.resolvingSymlinksInPath().appendingPathComponent(".jingyan/.library"))
        XCTAssertTrue(after.remote.fetchUrls.isEmpty)
        let address = "https://example.invalid/personal.git"
        let connected: PersonalLibrarySnapshot = try await bridge.call("connect", ["url": .string(address)])
        let fingerprint = try XCTUnwrap(connected.remote.fingerprint)
        XCTAssertEqual(connected.remote.fetchUrls, [address])
        XCTAssertFalse(connected.remote.approved)
        let _: PersonalLibrarySnapshot = try await bridge.call("approve_remote", ["fingerprint": .string(fingerprint)])
        let configured: PersonalLibrarySnapshot = try await bridge.call("configure",
            ["auto_push": .bool(true), "fingerprint": .string(fingerprint)])
        XCTAssertTrue(configured.policies.autoPush, "Empty branch can approve automatic upload")
        let config = URL(fileURLWithPath: after.checkout).appendingPathComponent(".git/config")
        let beforeConfig = try String(contentsOf: config, encoding: .utf8)
        let replacement = "https://example.invalid/replacement.git"
        try beforeConfig.replacingOccurrences(of: address, with: replacement).write(to: config, atomically: true,
                                                                                     encoding: .utf8)
        let inspected: PersonalLibrarySnapshot = try await bridge.call("inspect")
        XCTAssertEqual(inspected.remote.fetchUrls, [replacement])
        XCTAssertFalse(inspected.remote.approved)
        XCTAssertFalse(inspected.policies.autoPush)
        try beforeConfig.write(to: config, atomically: true, encoding: .utf8)
        let restored: PersonalLibrarySnapshot = try await bridge.call("inspect")
        XCTAssertFalse(restored.remote.approved, "Offline inspect permanently revoked stale permission")
    }

    func testInvalidEnvelopeAndNoncooperatingProcessReturnBoundedCredentialSafeFailures() async throws {
        let home = try TemporaryDirectory()
        let script = home.url.appendingPathComponent("fixture.py")
        let python = ProcessInfo.processInfo.environment["JINGYAN_TEST_PYTHON"] ?? "/usr/bin/python3"
        let bridge = PersonalLibraryBridge(home: home.url, executable: URL(fileURLWithPath: python),
                                            script: script, timeout: 0.20, grace: 0.35)
        for (program, code) in [
            ("print('not JSON')", "bridge_response"),
            ("import signal, time\nsignal.signal(signal.SIGTERM, signal.SIG_IGN)\ntime.sleep(30)", "bridge_timeout")
        ] {
            try Data(program.utf8).write(to: script)
            let start = ProcessInfo.processInfo.systemUptime
            do {
                let _: PersonalLibrarySnapshot = try await bridge.call("inspect")
                XCTFail("Expected \(code)")
            } catch {
                XCTAssertEqual(error as? PersonalLibraryFailure, PersonalLibraryFailure(code))
            }
            XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 3)
        }
    }

    func testDeadlineHonorsDelayedReceiptAfterTermExactlyOnce() async throws {
        let home = try TemporaryDirectory()
        let script = home.url.appendingPathComponent("cooperative.py")
        let program = """
            import json, signal, time
            count = 0
            def stop(signum, frame):
                global count
                count += 1
            signal.signal(signal.SIGTERM, stop)
            while not count:
                time.sleep(0.01)
            time.sleep(0.12)
            print(json.dumps({"version": 1, "ok": True, "result": count}))
            """
        try Data(program.utf8).write(to: script)
        let python = ProcessInfo.processInfo.environment["JINGYAN_TEST_PYTHON"] ?? "/usr/bin/python3"
        let bridge = PersonalLibraryBridge(home: home.url, executable: URL(fileURLWithPath: python),
                                           script: script, timeout: 0.3, grace: 1)
        let result: Int = try await bridge.call("push")
        XCTAssertEqual(result, 1)
    }

    func testEnvironmentExcludesUnrelatedSecretsAndKeepsGitUserPlumbing() async throws {
        let home = try TemporaryDirectory()
        let script = home.url.appendingPathComponent("environment.py")
        let program = """
            import json, os
            keys = ["JINGYAN_UNRELATED_TEST_SECRET", "HOME", "SSH_AUTH_SOCK"]
            print(json.dumps({"version": 1, "ok": True, "result": [k for k in keys if k in os.environ]}))
            """
        try Data(program.utf8).write(to: script)
        let previousAgent = ProcessInfo.processInfo.environment["SSH_AUTH_SOCK"]
        setenv("JINGYAN_UNRELATED_TEST_SECRET", "sentinel", 1)
        setenv("SSH_AUTH_SOCK", "/isolated/agent", 1)
        defer {
            unsetenv("JINGYAN_UNRELATED_TEST_SECRET")
            if let previousAgent { setenv("SSH_AUTH_SOCK", previousAgent, 1) } else { unsetenv("SSH_AUTH_SOCK") }
        }
        let python = ProcessInfo.processInfo.environment["JINGYAN_TEST_PYTHON"] ?? "/usr/bin/python3"
        let bridge = PersonalLibraryBridge(home: home.url, executable: URL(fileURLWithPath: python), script: script)
        let names: [String] = try await bridge.call("inspect")
        XCTAssertEqual(names, ["HOME", "SSH_AUTH_SOCK"])
    }
}
