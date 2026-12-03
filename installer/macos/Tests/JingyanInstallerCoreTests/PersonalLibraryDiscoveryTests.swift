import Foundation
import XCTest
@testable import JingyanInstallerCore

final class PersonalLibraryDiscoveryTests: XCTestCase {
    func testEmptyLegacyLocationIsHiddenEvenWhenManagementSkillAndBackupsRemain() throws {
        let temporary = try TemporaryDirectory()
        let checkout = try personalCheckout(in: temporary.url)
        let root = checkout.deletingLastPathComponent()
        _ = try makeRuntime(in: root)
        let backup = root.appendingPathComponent(".backups/old-entry")
        try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
        try Data("---\nid: old\ntitle: Old\nkind: solution\n---\nBody".utf8)
            .write(to: backup.appendingPathComponent("JINGYAN.md"))
        let service = JingyanLibraryService()
        let snapshot = try service.snapshot(home: temporary.url)
        XCTAssertEqual(snapshot.sources.map(\.id), ["personal"])
        XCTAssertTrue(snapshot.documents.isEmpty)
        XCTAssertTrue(try service.legacySnapshot(home: temporary.url).sources.isEmpty)
        XCTAssertTrue(root.appendingPathComponent("jingyan/SKILL.md").exists)
        XCTAssertTrue(backup.appendingPathComponent("JINGYAN.md").exists)
    }

    func testDiscoversPersonalAndLegacyButNotBrowseCacheOrAliases() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let root = home.appendingPathComponent(".jingyan")
        let personal = root.appendingPathComponent(".library")
        let cache = root.appendingPathComponent(".browse/source")
        defer { try? FileManager.default.removeItem(at: home) }
        for (parent, key) in [(root, "legacy"), (personal, "personal"), (cache, "cached")] {
            let package = parent.appendingPathComponent(key)
            try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
            try Data("---\nid: \(key)\ntitle: \(key)\nkind: solution\n---\nbody\n".utf8)
                .write(to: package.appendingPathComponent("JINGYAN.md"))
        }
        try FileManager.default.createDirectory(at: personal.appendingPathComponent(".git"),
                                                withIntermediateDirectories: false)
        let service = JingyanLibraryService()
        let snapshot = try service.snapshot(home: home)
        XCTAssertEqual(Set(snapshot.documents.map(\.packageName)), ["legacy", "personal"])
        let legacy = try XCTUnwrap(snapshot.documents.first { $0.packageName == "legacy" })
        XCTAssertThrowsError(try service.delete(legacy)) { error in
            guard case RepositoryError.readOnly = error else { return XCTFail("Wrong error: \(error)") }
        }
        let alias = home.appendingPathComponent("cache-alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: cache)
        let forged = JingyanSource(id: "project", kind: .project, name: "Project", root: alias, available: true)
        XCTAssertThrowsError(try service.importResource(from: legacy.packageURL, to: forged))
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.appendingPathComponent("legacy").path))
        XCTAssertThrowsError(try service.exportResource(legacy, to: alias))
        XCTAssertThrowsError(try service.exportArchive([legacy], to: alias.appendingPathComponent("export.zip")))
        let registry: [String: Any] = ["version": 1, "projects": [
            ["root": home.path, "name": "Alias", "jingyan": "cache-alias"],
            ["root": cache.path, "name": "Cache", "jingyan": "."]
        ]]
        try JSONSerialization.data(withJSONObject: registry).write(to: root.appendingPathComponent(".projects.json"))
        let after = try service.snapshot(home: home)
        XCTAssertFalse(after.sources.contains { $0.kind == .project })
        XCTAssertEqual(Set(after.documents.map(\.packageName)), ["legacy", "personal"])
    }

    func testNativeImportRejectsEmbeddedGitDirectoryBeforeWritingDestination() throws {
        let temporary = try TemporaryDirectory()
        let checkout = try personalCheckout(in: temporary.url)
        let incoming = temporary.url.appendingPathComponent("incoming/sample")
        try FileManager.default.createDirectory(at: incoming.appendingPathComponent("nested/.GiT"),
                                                withIntermediateDirectories: true)
        try Data("---\nid: sample\ntitle: Sample\nkind: solution\n---\nBody".utf8)
            .write(to: incoming.appendingPathComponent("JINGYAN.md"))
        let service = JingyanLibraryService()
        let source = try XCTUnwrap(service.snapshot(home: temporary.url).sources.first(where: \.writable))
        XCTAssertThrowsError(try service.importResource(from: incoming, to: source))
        XCTAssertFalse(FileManager.default.fileExists(atPath: checkout.appendingPathComponent("sample").path))
    }
}
