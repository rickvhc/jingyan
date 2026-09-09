import Foundation
import XCTest
@testable import JingyanInstallerCore

final class InstallerServiceTests: XCTestCase {
    func testOnlyValidAgentInstallationsDismissOnboarding() {
        let conflict = InstallPreview(
            sourceHash: "hash",
            libraryState: .current,
            agentStates: [.codex: .conflict("invalid package")]
        )
        let updateAvailable = InstallPreview(
            sourceHash: "hash",
            libraryState: .current,
            agentStates: [.codex: .updateAvailable]
        )

        XCTAssertFalse(conflict.hasInstalledAgent)
        XCTAssertTrue(updateAvailable.hasInstalledAgent)
    }

    func testInstallPublishesLibraryAndSelectedAgents() throws {
        let temporary = try TemporaryDirectory()
        let source = try makeRuntime(in: temporary.url.appendingPathComponent("source"))
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)

        let outcomes = try InstallerService().install(
            source: source,
            home: home,
            agents: [.codex, .claudeCode]
        )

        XCTAssertEqual(outcomes.map(\.status), ["installed", "installed", "installed"])
        XCTAssertTrue(
            home.appendingPathComponent(".jingyan/jingyan/SKILL.md").isFile
        )
        XCTAssertTrue(
            home.appendingPathComponent(".agents/skills/jingyan/SKILL.md").isFile
        )
        XCTAssertTrue(
            home.appendingPathComponent(".claude/skills/jingyan/SKILL.md").isFile
        )
        XCTAssertFalse(home.appendingPathComponent(".jingyan/.config.json").exists)

        let registry = try loadRegistry(home: home)
        let records = try XCTUnwrap(registry["installations"] as? [[String: Any]])
        XCTAssertEqual(records.count, 3)
        XCTAssertEqual(Set(records.compactMap { $0["agent"] as? String }), [
            "custom",
            "codex",
            "claude-code",
        ])
        XCTAssertEqual(Set(records.compactMap { $0["source_hash"] as? String }).count, 1)
    }

    func testPreviewAndReinstallReportCurrentAndUnchanged() throws {
        let temporary = try TemporaryDirectory()
        let source = try makeRuntime(in: temporary.url.appendingPathComponent("source"))
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let service = InstallerService()

        let before = try service.preview(source: source, home: home)
        XCTAssertEqual(before.libraryState, .missing)
        XCTAssertEqual(before.agentStates[.codex], .missing)
        XCTAssertFalse(before.hasInstalledAgent)

        _ = try service.install(source: source, home: home, agents: [.codex])
        let after = try service.preview(source: source, home: home)
        let outcomes = try service.install(source: source, home: home, agents: [.codex])

        XCTAssertEqual(after.libraryState, .current)
        XCTAssertEqual(after.agentStates[.codex], .current)
        XCTAssertTrue(after.hasInstalledAgent)
        XCTAssertEqual(outcomes.map(\.status), ["unchanged", "unchanged"])
        XCTAssertTrue(outcomes.allSatisfy { $0.backup == nil })
    }

    func testUpdateCreatesRecoverableBackup() throws {
        let temporary = try TemporaryDirectory()
        let source = try makeRuntime(in: temporary.url.appendingPathComponent("source"))
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let service = InstallerService()
        _ = try service.install(source: source, home: home, agents: [.codex])
        let targetScript = home.appendingPathComponent(
            ".agents/skills/jingyan/scripts/jingyan.py"
        )
        try Data("user edit\n".utf8).write(to: targetScript)

        let preview = try service.preview(source: source, home: home)
        let outcomes = try service.install(source: source, home: home, agents: [.codex])
        let codexOutcome = try XCTUnwrap(outcomes.last)
        let backup = try XCTUnwrap(codexOutcome.backup)

        XCTAssertEqual(preview.agentStates[.codex], .updateAvailable)
        XCTAssertEqual(codexOutcome.status, "updated")
        XCTAssertTrue(backup.appendingPathComponent("SKILL.md").isFile)
        XCTAssertEqual(
            try String(
                contentsOf: backup.appendingPathComponent("scripts/jingyan.py"),
                encoding: .utf8
            ),
            "user edit\n"
        )
        XCTAssertEqual(try RuntimePackage(url: codexOutcome.target).hash, codexOutcome.sourceHash)
    }

    func testCorruptRegistryStopsBeforeWritingTargets() throws {
        let temporary = try TemporaryDirectory()
        let source = try makeRuntime(in: temporary.url.appendingPathComponent("source"))
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let jingyan = home.appendingPathComponent(".jingyan", isDirectory: true)
        try FileManager.default.createDirectory(at: jingyan, withIntermediateDirectories: true)
        try Data("not json\n".utf8).write(
            to: jingyan.appendingPathComponent(".installations.json")
        )

        XCTAssertThrowsError(
            try InstallerService().install(source: source, home: home, agents: [.codex])
        )
        XCTAssertFalse(jingyan.appendingPathComponent("jingyan").exists)
        XCTAssertFalse(home.appendingPathComponent(".agents").exists)
    }

    func testSymlinkTargetIsRejectedWithoutTouchingDestination() throws {
        let temporary = try TemporaryDirectory()
        let source = try makeRuntime(in: temporary.url.appendingPathComponent("source"))
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let libraryRoot = home.appendingPathComponent(".jingyan", isDirectory: true)
        let outside = temporary.url.appendingPathComponent("outside", isDirectory: true)
        try FileManager.default.createDirectory(at: libraryRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let marker = outside.appendingPathComponent("marker.txt")
        try Data("preserve".utf8).write(to: marker)
        try FileManager.default.createSymbolicLink(
            at: libraryRoot.appendingPathComponent("jingyan"),
            withDestinationURL: outside
        )

        XCTAssertThrowsError(
            try InstallerService().install(source: source, home: home, agents: [.codex])
        )
        XCTAssertEqual(try String(contentsOf: marker, encoding: .utf8), "preserve")
        XCTAssertFalse(home.appendingPathComponent(".agents").exists)
    }

    func testRegularFileTargetIsRejectedWithoutOverwrite() throws {
        let temporary = try TemporaryDirectory()
        let source = try makeRuntime(in: temporary.url.appendingPathComponent("source"))
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let target = AgentKind.codex.skillTarget(home: home)
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("preserve".utf8).write(to: target)

        XCTAssertThrowsError(
            try InstallerService().install(source: source, home: home, agents: [.codex])
        )
        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "preserve")
        XCTAssertFalse(
            home.appendingPathComponent(".jingyan/jingyan").exists,
            "Selected target conflicts must stop before publishing the personal library"
        )
    }

    func testUnselectedAgentsAreNotCreated() throws {
        let temporary = try TemporaryDirectory()
        let source = try makeRuntime(in: temporary.url.appendingPathComponent("source"))
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)

        _ = try InstallerService().install(source: source, home: home, agents: [.codex])

        XCTAssertFalse(home.appendingPathComponent(".claude").exists)
        XCTAssertFalse(home.appendingPathComponent(".workbuddy").exists)
        XCTAssertFalse(home.appendingPathComponent(".codebuddy").exists)
    }

    func testOverlappingSourceAndLibraryTargetIsRejected() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let sourceParent = home.appendingPathComponent(".jingyan", isDirectory: true)
        let source = try makeRuntime(in: sourceParent)

        XCTAssertThrowsError(
            try InstallerService().install(source: source, home: home, agents: [])
        ) { error in
            guard case InstallerError.pathOverlap = error else {
                return XCTFail("Expected pathOverlap, got \(error)")
            }
        }
    }

    func testResolvedLibraryAndAgentOverlapStopsBeforePublishing() throws {
        let temporary = try TemporaryDirectory()
        let source = try makeRuntime(in: temporary.url.appendingPathComponent("source"))
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let jingyan = home.appendingPathComponent(".jingyan", isDirectory: true)
        let agents = home.appendingPathComponent(".agents", isDirectory: true)
        try FileManager.default.createDirectory(at: jingyan, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: agents.appendingPathComponent("skills"),
            withDestinationURL: jingyan
        )

        XCTAssertThrowsError(
            try InstallerService().install(source: source, home: home, agents: [.codex])
        ) { error in
            guard case InstallerError.pathOverlap = error else {
                return XCTFail("Expected pathOverlap, got \(error)")
            }
        }
        XCTAssertFalse(jingyan.appendingPathComponent("jingyan").exists)
    }

    func testRegistryFailureReportsCompletedUpdateAndBackup() throws {
        let temporary = try TemporaryDirectory()
        let source = try makeRuntime(in: temporary.url.appendingPathComponent("source"))
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let library = home.appendingPathComponent(
            ".jingyan/jingyan",
            isDirectory: true
        )
        try RuntimePackage(url: source).copy(to: library)
        let script = library.appendingPathComponent("scripts/jingyan.py")
        try Data("user edit\n".utf8).write(to: script)
        let service = InstallerService(beforeRegistryWrite: {
            throw InstallerError.fileOperation("injected registry failure")
        })

        XCTAssertThrowsError(
            try service.install(source: source, home: home, agents: [])
        ) { error in
            guard case InstallerError.partialFailure(_, let outcomes) = error else {
                return XCTFail("Expected partialFailure, got \(error)")
            }
            XCTAssertEqual(outcomes.count, 1)
            XCTAssertEqual(outcomes[0].status, "updated")
            guard let backup = outcomes[0].backup else {
                return XCTFail("Expected a recoverable backup path")
            }
            XCTAssertEqual(
                try? String(
                    contentsOf: backup.appendingPathComponent("scripts/jingyan.py"),
                    encoding: .utf8
                ),
                "user edit\n"
            )
        }
    }

    func testRegistryPreservesUnknownRecordsAndFields() throws {
        let temporary = try TemporaryDirectory()
        let source = try makeRuntime(in: temporary.url.appendingPathComponent("source"))
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let jingyan = home.appendingPathComponent(".jingyan", isDirectory: true)
        try FileManager.default.createDirectory(at: jingyan, withIntermediateDirectories: true)
        let registry: [String: Any] = [
            "version": 1,
            "future": ["enabled": true],
            "installations": [
                [
                    "name": "another-skill",
                    "agent": "custom",
                    "scope": "user",
                    "target": temporary.url.appendingPathComponent("other").path,
                    "source": temporary.url.appendingPathComponent("source-other").path,
                    "source_hash": "abc",
                    "installed_at": "2026-08-10T12:00:00Z",
                    "future_field": "keep",
                ],
            ],
        ]
        let data = try JSONSerialization.data(withJSONObject: registry)
        try data.write(to: jingyan.appendingPathComponent(".installations.json"))

        _ = try InstallerService().install(source: source, home: home, agents: [.codex])

        let updated = try loadRegistry(home: home)
        XCTAssertEqual(
            (updated["future"] as? [String: Bool])?["enabled"],
            true
        )
        let records = try XCTUnwrap(updated["installations"] as? [[String: Any]])
        let preserved = try XCTUnwrap(
            records.first { ($0["name"] as? String) == "another-skill" }
        )
        XCTAssertEqual(preserved["future_field"] as? String, "keep")
    }

    func testConcurrentInstallsLeaveCompleteTargetsAndRegistry() throws {
        let temporary = try TemporaryDirectory()
        let source = try makeRuntime(in: temporary.url.appendingPathComponent("source"))
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let group = DispatchGroup()
        let queue = DispatchQueue(
            label: "jingyan-installer-tests.concurrent",
            attributes: .concurrent
        )
        let errorsLock = NSLock()
        var errors: [Error] = []

        for _ in 0..<8 {
            group.enter()
            queue.async {
                defer { group.leave() }
                do {
                    _ = try InstallerService().install(
                        source: source,
                        home: home,
                        agents: [.codex]
                    )
                } catch {
                    errorsLock.lock()
                    errors.append(error)
                    errorsLock.unlock()
                }
            }
        }

        XCTAssertEqual(group.wait(timeout: .now() + 30), .success)
        XCTAssertTrue(errors.isEmpty, "Concurrent errors: \(errors)")
        let library = try RuntimePackage(
            url: home.appendingPathComponent(".jingyan/jingyan")
        )
        let codex = try RuntimePackage(url: AgentKind.codex.skillTarget(home: home))
        XCTAssertEqual(library.hash, codex.hash)
        let registry = try loadRegistry(home: home)
        let records = try XCTUnwrap(registry["installations"] as? [[String: Any]])
        XCTAssertEqual(records.count, 2)
    }

    private func loadRegistry(home: URL) throws -> [String: Any] {
        let path = home.appendingPathComponent(".jingyan/.installations.json")
        let data = try Data(contentsOf: path)
        return try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
    }
}
