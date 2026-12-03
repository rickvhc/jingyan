import Foundation
import XCTest
@testable import JingyanInstallerApp
@testable import JingyanInstallerCore

@MainActor
final class RepositoryLibraryIntegrationTests: XCTestCase {
    func testRefreshAfterMigrationRemovesLegacyFilterAndShowsMigratedEntry() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let root = home.appendingPathComponent(".jingyan")
        let checkout = root.appendingPathComponent(".library")
        let oldPackage = root.appendingPathComponent("sample")
        try FileManager.default.createDirectory(at: checkout.appendingPathComponent(".git"),
                                                withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: oldPackage, withIntermediateDirectories: true)
        try Data("---\nid: sample\ntitle: Sample\nkind: solution\n---\nBody".utf8)
            .write(to: oldPackage.appendingPathComponent("JINGYAN.md"))
        let model = JingyanLibraryViewModel(home: home)
        await model.refresh()
        XCTAssertTrue(model.sources.contains { $0.id == "global" })
        model.selectFilter("global")
        XCTAssertEqual(model.filteredDocuments.count, 1)
        try FileManager.default.moveItem(at: oldPackage, to: checkout.appendingPathComponent("sample"))
        await model.refresh()
        XCTAssertFalse(model.sources.contains { $0.id == "global" })
        XCTAssertEqual(model.selectedFilterID, JingyanLibraryViewModel.allFilterID)
        XCTAssertEqual(model.filteredDocuments.map(\.packageName), ["sample"])
        XCTAssertEqual(model.filteredDocuments.first?.source.id, "personal")
    }

    func testNativeImportPreservesFilesWhenCommitCannotBeRecorded() async throws {
        let fixture = try LibraryBridgeFixture(recordFails: true)
        defer { fixture.dispose() }
        let checkout = fixture.home.appendingPathComponent(".jingyan/.library")
        let incoming = fixture.home.appendingPathComponent("incoming/sample")
        try FileManager.default.createDirectory(at: checkout.appendingPathComponent(".git"),
                                                withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
        try Data("---\nid: sample\ntitle: Sample\nkind: solution\n---\nBody".utf8)
            .write(to: incoming.appendingPathComponent("JINGYAN.md"))
        let archive = fixture.home.appendingPathComponent("source.zip")
        try ZipArchiveTool.create(fromContentsOf: incoming.deletingLastPathComponent(), at: archive)
        let repositories = RepositoryViewModel(bridge: fixture.bridge)
        await repositories.refresh()
        let library = JingyanLibraryViewModel(home: fixture.home, repositories: repositories)
        await library.refresh()
        let source = try XCTUnwrap(library.preferredImportSource)
        let imported = await library.importArchive(from: archive, to: source)
        XCTAssertTrue(imported)
        XCTAssertEqual(library.selectedDocument?.packageName, "sample")
        XCTAssertTrue(FileManager.default.fileExists(atPath: checkout.appendingPathComponent("sample/JINGYAN.md").path))
        XCTAssertEqual(repositories.noticeKey, "repositories.saved.pending")
        XCTAssertEqual(repositories.error as? PersonalLibraryFailure, PersonalLibraryFailure("staged_changes"))
        let request = try XCTUnwrap(fixture.requests().last?["arguments"] as? [String: Any])
        XCTAssertEqual(request["action"] as? String, "import")
        XCTAssertEqual(request["packages"] as? [String], ["sample"])
    }

    func testRefreshDuringInitialLoadCoalescesAndShowsNewPersonalCheckout() async throws {
        let fixture = try LibraryBridgeFixture()
        defer { fixture.dispose() }
        let home = fixture.home
        let service = JingyanLibraryService()
        let original = try service.snapshot(home: home)
        let entered = expectation(description: "Initial filesystem snapshot entered")
        let gate = RepositorySnapshotGate()
        let library = JingyanLibraryViewModel(home: home, snapshotReader: {
            if gate.firstRead() {
                entered.fulfill()
                _ = gate.release.wait(timeout: .now() + 5)
                return original
            }
            return try service.snapshot(home: home)
        })
        let initialRefresh = Task { await library.refresh() }
        await fulfillment(of: [entered], timeout: 5)
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".jingyan/.library/.git"),
                                                withIntermediateDirectories: true)
        let changedRefresh = Task { await library.refresh() }
        await Task.yield()
        gate.release.signal()
        await initialRefresh.value
        await changedRefresh.value
        XCTAssertTrue(library.sources.contains { $0.repositoryID == "local" })
        XCTAssertFalse(library.loading)
    }

    func testBrowseConflictCancelAndReplaceUseOnlySelectedRevisionAndHash() async throws {
        let fixture = try LibraryBridgeFixture()
        defer { fixture.dispose() }
        let model = RepositoryBrowserModel(bridge: fixture.bridge)
        await model.browse("https://example.invalid/personal-library.git")
        let entry = try XCTUnwrap(model.result?.packages.first)
        await model.inspect(entry)
        XCTAssertEqual(model.preview?.text, "# Sample")
        model.selection = [entry.path]
        let unconfirmed = await model.requestImport()
        XCTAssertNil(unconfirmed)
        let canceled = try XCTUnwrap(model.conflicts)
        model.cancelConflict(canceled)
        let stale = await model.confirmConflict(canceled, replacing: [entry.path])
        XCTAssertNil(stale)
        XCTAssertEqual(try fixture.operations(), ["browse", "preview"])
        _ = await model.requestImport()
        let request = try XCTUnwrap(model.conflicts)
        let imported = await model.confirmConflict(request, replacing: [entry.path])
        XCTAssertEqual(imported?.committed, true)
        let arguments = try XCTUnwrap(fixture.requests().last?["arguments"] as? [String: Any])
        XCTAssertEqual(arguments["revision"] as? String, "def")
        XCTAssertEqual(arguments["packages"] as? [String], [entry.path])
        XCTAssertEqual(arguments["overwrite"] as? [String: String], [entry.name: "reviewed-hash"])
    }

    func testStartupSetupCanBeDismissedWithoutRunningGitOperation() async throws {
        let fixture = try LibraryBridgeFixture(setupNeeded: true)
        defer { fixture.dispose() }
        let model = RepositoryViewModel(bridge: fixture.bridge)
        await model.startup()
        let request = try XCTUnwrap(model.consent)
        guard case .setup = request.choice else { return XCTFail("Expected first-run setup") }
        model.cancel(request)
        await model.setup(request, url: nil)
        XCTAssertEqual(try fixture.operations(), ["startup"])
    }
}

private final class RepositorySnapshotGate: @unchecked Sendable {
    let release = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var reads = 0

    func firstRead() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        reads += 1
        return reads == 1
    }
}
