import JingyanInstallerCore
import XCTest
@testable import JingyanInstallerApp

@MainActor
final class UpdateViewModelTests: XCTestCase {
    func testAutomaticCheckDefaultsOnAndRunsAtMostOncePerLaunchAndDay() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        var checks = 0
        let operations = UpdateOperations(check: { _ in checks += 1; return nil },
                                          download: { _, _, _ in throw CancellationError() })
        let now = Date(timeIntervalSince1970: 100_000)
        let model = UpdateViewModel(currentVersion: "0.1.0", defaults: defaults, operations: operations,
                                    now: { now })
        XCTAssertTrue(model.automaticChecks)
        await model.startup()
        await model.startup()
        XCTAssertEqual(checks, 1)
        let reconstructed = UpdateViewModel(currentVersion: "0.1.0", defaults: defaults, operations: operations,
                                            now: { now.addingTimeInterval(100) })
        await reconstructed.startup()
        XCTAssertEqual(checks, 1)
        await reconstructed.check()
        XCTAssertEqual(checks, 2, "Manual checks remain available within the automatic interval")
        reconstructed.automaticChecks = false
        XCTAssertFalse(UpdateViewModel(defaults: defaults, operations: operations).automaticChecks)
    }

    func testCheckFailureDoesNotReportUpToDate() async {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let operations = UpdateOperations(check: { _ in throw ReleaseUpdateError.httpStatus(403) },
                                          download: { _, _, _ in throw CancellationError() })
        let model = UpdateViewModel(defaults: defaults, operations: operations)
        await model.check()
        XCTAssertEqual(model.error, .httpStatus(403))
        XCTAssertFalse(model.upToDate)
        XCTAssertFalse(model.checking)
    }

    func testFreshCheckDoesNotOfferPreviouslyDownloadedFileForAnotherRelease() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        var result: ReleaseUpdate? = try releaseFixture()
        let operations = UpdateOperations(check: { _ in result }, download: { _, _, _ in
            URL(fileURLWithPath: "/unused-fixture-download.dmg")
        })
        let model = UpdateViewModel(defaults: defaults, operations: operations)
        await model.check()
        await model.download()
        XCTAssertNotNil(model.downloadedURL)
        result = nil
        await model.check()
        XCTAssertNil(model.downloadedURL, "A new check must not associate an old DMG with its result")
    }

    func testCancelledDownloadIgnoresLateProgressAndCannotOpen() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let release = try releaseFixture()
        var progressCallback: (@Sendable (Double) -> Void)?
        var continuation: CheckedContinuation<URL, Error>?
        var opened = false
        let operations = UpdateOperations(check: { _ in release }, download: { _, _, progress in
            progressCallback = progress
            return try await withCheckedThrowingContinuation { continuation = $0 }
        })
        let model = UpdateViewModel(defaults: defaults, operations: operations, open: { _ in opened = true })
        await model.check()
        XCTAssertTrue(model.updateAvailable)
        let started = expectation(description: "download reached fixture")
        let task = Task {
            await model.download()
            started.fulfill()
        }
        while continuation == nil { await Task.yield() }
        model.cancelDownload()
        progressCallback?(0.8)
        continuation?.resume(throwing: CancellationError())
        await task.value
        await fulfillment(of: [started], timeout: 1)
        await Task.yield()
        XCTAssertNil(model.downloadProgress)
        XCTAssertNil(model.downloadedURL)
        model.openDownload()
        XCTAssertFalse(opened)
    }

    private func releaseFixture() throws -> ReleaseUpdate {
        let json = """
        {"tag_name":"v1.2.0","draft":false,"prerelease":false,"body":"Notes","assets":[
        {"name":"Jingyan-1.2.0-macOS-universal.dmg","state":"uploaded","size":4,
        "browser_download_url":"https://github.com/rickvhc/jingyan/releases/download/v1.2.0/Jingyan-1.2.0-macOS-universal.dmg"}]}
        """
        return try XCTUnwrap(ReleaseUpdate.available(data: Data(json.utf8), currentVersion: "0.1.0"))
    }
}
