import CryptoKit
import XCTest
@testable import JingyanInstallerCore

final class ReleaseUpdateTests: XCTestCase {
    func testStableVersionsCompareNumericallyAndRejectNonStableTags() throws {
        XCTAssertGreaterThan(try XCTUnwrap(ReleaseVersion("v1.10.0")), try XCTUnwrap(ReleaseVersion("1.9.9")))
        XCTAssertEqual(ReleaseVersion("1.2.3+build.1"), ReleaseVersion("1.2.3"))
        for invalid in ["nightly", "1.2", "01.2.3", "1.2.3-beta.1", "1.2.3+", "1.2.3/evil"] {
            XCTAssertNil(ReleaseVersion(invalid), invalid)
        }
    }

    func testSelectsOnlyExactUniversalAssetAndNeverDowngrades() throws {
        let data = fixture(version: "v1.2.0")
        let release = try ReleaseUpdate.available(data: data, currentVersion: "1.1.9")
        XCTAssertEqual(release?.asset.name, "Jingyan-1.2.0-macOS-universal.dmg")
        XCTAssertNil(try ReleaseUpdate.available(data: data, currentVersion: "1.2.0"))
        XCTAssertNil(try ReleaseUpdate.available(data: data, currentVersion: "2.0.0"))
        XCTAssertThrowsError(try ReleaseUpdate.available(data: fixture(prerelease: true), currentVersion: "0.1.0"))
        XCTAssertThrowsError(try ReleaseUpdate.available(data: fixture(draft: true), currentVersion: "0.1.0"))
        XCTAssertThrowsError(try ReleaseUpdate.available(data: fixture(name: "Jingyan-1.2.0-macOS-arm64.dmg"),
                                                       currentVersion: "0.1.0"))
    }

    func testRejectsUnsafeInitialAndRedirectURLs() throws {
        for value in ["http://github.com/rickvhc/jingyan/releases/download/v1.2.0/a.dmg",
                      "https://github.com.evil.test/a", "https://user@github.com/a",
                      "https://github.com/other/repo/releases/download/v1.2.0/a.dmg",
                      "https://github.com:444/rickvhc/jingyan/releases/download/v1.2.0/a.dmg"] {
            XCTAssertFalse(ReleaseURLPolicy.asset(URL(string: value)!))
        }
        XCTAssertTrue(ReleaseURLPolicy.redirect(URL(string: "https://release-assets.githubusercontent.com/a?x=y")!))
        XCTAssertFalse(ReleaseURLPolicy.redirect(URL(string: "https://objects.githubusercontent.com/a")!))
        XCTAssertFalse(ReleaseURLPolicy.redirect(URL(string: "http://release-assets.githubusercontent.com/a")!))
    }

    func testRedirectDelegateRejectsForeignDowngradeAndCredentialDestinations() {
        let transfer = ReleaseTransfer(configuration: .ephemeral, maximumSize: 10, file: nil,
                                       api: false, progress: { _ in })
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let initial = URL(string: "https://github.com/rickvhc/jingyan/releases/download/v1.2.0/a.dmg")!
        let response = HTTPURLResponse(url: initial, statusCode: 302, httpVersion: "HTTP/1.1",
                                       headerFields: nil)!
        let task = session.dataTask(with: initial)
        for value in ["https://evil.test/file?secret=signed", "http://release-assets.githubusercontent.com/a",
                      "https://user:password@release-assets.githubusercontent.com/a"] {
            transfer.urlSession(session, task: task, willPerformHTTPRedirection: response,
                                newRequest: URLRequest(url: URL(string: value)!)) { request in
                XCTAssertNil(request)
            }
        }
        transfer.urlSession(session, task: task, willPerformHTTPRedirection: response,
                            newRequest: URLRequest(url: URL(string:
                                "https://release-assets.githubusercontent.com/a?secret=signed")!)) {
            XCTAssertNotNil($0)
        }
    }

    func testMockCheckErrorsDoNotBecomeUpToDate() async throws {
        let service = service(status: 403, data: Data("rate limit".utf8))
        do {
            _ = try await service.check(currentVersion: "0.1.0")
            XCTFail("HTTP failure must not be up to date")
        } catch { XCTAssertEqual(error as? ReleaseUpdateError, .httpStatus(403)) }
    }

    func testMockCheckFindsStableReleaseWithoutAuthentication() async throws {
        let service = service(status: 200, data: fixture())
        let result = try await service.check(currentVersion: "0.1.0")
        XCTAssertEqual(result?.version.description, "1.2.0")
        XCTAssertNil(ReleaseFixtureProtocol.lastRequest?.value(forHTTPHeaderField: "Authorization"))
    }

    func testStreamingDownloadVerifiesSizeDigestQuarantineAndNeverOverwrites() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let bytes = Data("verified dmg fixture".utf8)
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let release = try XCTUnwrap(ReleaseUpdate.available(data: fixture(size: bytes.count, digest: "sha256:\(digest)"),
                                                          currentVersion: "0.1.0"))
        let service = service(status: 200, data: bytes)
        let result = try await service.download(release.asset, directory: directory, progress: { _ in })
        XCTAssertEqual(try Data(contentsOf: result), bytes)
        XCTAssertTrue(try result.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties != nil)
        let second = try await service.download(release.asset, directory: directory, progress: { _ in })
        XCTAssertNotEqual(result, second)
        XCTAssertEqual(try Data(contentsOf: result), bytes)
    }

    func testSizeAndDigestFailuresLeaveNoFiles() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        for (size, digest) in [(2, nil as String?), (8, nil), (4, "sha256:" + String(repeating: "0", count: 64))] {
            let release = try XCTUnwrap(ReleaseUpdate.available(data: fixture(size: size, digest: digest),
                                                              currentVersion: "0.1.0"))
            do {
                _ = try await service(status: 200, data: Data("test".utf8))
                    .download(release.asset, directory: directory, progress: { _ in })
                XCTFail("Invalid bytes must fail")
            } catch { XCTAssertNotNil(error as? ReleaseUpdateError) }
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
        }
    }

    func testCancellationCleansTemporaryDownload() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let asset = try XCTUnwrap(ReleaseUpdate.available(data: fixture(size: 4), currentVersion: "0.1.0")).asset
        let service = service(status: 200, data: Data("test".utf8))
        let task = Task { try await service.download(asset, directory: directory, progress: { _ in }) }
        task.cancel()
        do { _ = try await task.value; XCTFail("Cancelled task must not return a download") } catch {}
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
    }

    func testInFlightCancellationStopsRequestAndCleansPartialDownload() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let firstChunk = expectation(description: "first chunk written")
        let requestStopped = expectation(description: "suspended request stopped")
        SuspendedReleaseProtocol.stopped = { requestStopped.fulfill() }
        defer { SuspendedReleaseProtocol.stopped = nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SuspendedReleaseProtocol.self]
        let service = ReleaseUpdateService(configuration: configuration)
        let asset = try XCTUnwrap(ReleaseUpdate.available(data: fixture(size: 131_072),
                                                        currentVersion: "0.1.0")).asset
        let task = Task {
            try await service.download(asset, directory: directory, progress: { progress in
                if progress == 0.5 { firstChunk.fulfill() }
            })
        }
        defer { task.cancel() }
        await fulfillment(of: [firstChunk], timeout: 2)
        let partials = try FileManager.default.contentsOfDirectory(at: directory,
                                                                 includingPropertiesForKeys: nil)
        XCTAssertEqual(partials.count, 1, "an in-flight request must have a temporary file")
        if let partial = partials.first {
            XCTAssertEqual(try Data(contentsOf: partial), Data(repeating: 0x61, count: 65_536))
            XCTAssertNotEqual(partial.lastPathComponent, asset.name)
        }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Cancelled in-flight task must not publish a download")
        } catch { XCTAssertTrue(error is CancellationError) }
        await fulfillment(of: [requestStopped], timeout: 2)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
    }

    private func service(status: Int, data: Data) -> ReleaseUpdateService {
        ReleaseFixtureProtocol.status = status
        ReleaseFixtureProtocol.bytes = data
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ReleaseFixtureProtocol.self]
        return ReleaseUpdateService(configuration: configuration)
    }

    private func fixture(version: String = "v1.2.0", prerelease: Bool = false, draft: Bool = false,
                         name: String = "Jingyan-1.2.0-macOS-universal.dmg", size: Int = 4,
                         digest: String? = nil) -> Data {
        let asset: [String: Any] = ["name": name, "size": size, "state": "uploaded",
                                  "digest": digest as Any? ?? NSNull(),
                                  "browser_download_url": "https://github.com/rickvhc/jingyan/releases/download/v1.2.0/\(name)"]
        return try! JSONSerialization.data(withJSONObject: ["tag_name": version, "prerelease": prerelease,
                                                            "draft": draft, "body": "Plain release notes",
                                                            "assets": [asset]])
    }
}

private final class ReleaseFixtureProtocol: URLProtocol {
    static var status = 200
    static var bytes = Data()
    static var lastRequest: URLRequest?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lastRequest = request
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: "HTTP/1.1",
                                       headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.bytes)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private final class SuspendedReleaseProtocol: URLProtocol {
    static var stopped: (() -> Void)?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Length": "131072"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(repeating: 0x61, count: 65_536))
        // Leave the stream suspended: only cancellation may stop this request.
    }
    override func stopLoading() { Self.stopped?() }
}
