import Foundation
import XCTest
@testable import JingyanInstallerApp
@testable import JingyanInstallerCore

struct LibraryBridgeFixture {
    let home: URL
    let bridge: PersonalLibraryBridge
    let log: URL

    init(behind: Int = 0, autoUpdate: Bool = false, available: Bool = true, setupNeeded: Bool = false,
         approved: Bool = true, recordFails: Bool = false, changedRemote: Bool = false,
         startupFails: Bool = false, inspectFails: Bool = false, disconnectFails: Bool = false) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        home = root
        log = root.appendingPathComponent("operations.jsonl")
        let script = root.appendingPathComponent("fixture.py")
        let executable = ProcessInfo.processInfo.environment["JINGYAN_TEST_PYTHON"] ?? "/usr/bin/python3"
        bridge = PersonalLibraryBridge(home: root, executable: URL(fileURLWithPath: executable), script: script)
        try Data("""
        import json, pathlib, sys
        r = json.load(sys.stdin)
        home = pathlib.Path(r['home'])
        with (home / 'operations.jsonl').open('a') as log:
            log.write(json.dumps(r) + '\\n')
        op = r['operation']
        url = 'https://example.invalid/personal-library.git'
        if (\(changedRemote ? "True" : "False") or (home / 'changed').exists()) and op == 'inspect':
            url = 'https://example.invalid/changed.git'
        state = dict(setup_needed=\(setupNeeded ? "True" : "False"),
                     git_available=\(available ? "True" : "False"),
                     checkout=str(home / '.jingyan' / '.library'), legacy_available=False,
                     policies=dict(check_on_startup=True, auto_update=\(autoUpdate ? "True" : "False"),
                                   auto_push=False),
                     remote=dict(fetch_urls=[url], push_urls=[url], fingerprint='test-fingerprint',
                                 approved=\(approved ? "True" : "False")),
                     status=dict(branch='main', head='abc', dirty=False, ahead=0, behind=\(behind),
                                 pending_commits=['abc'], remote_head='def', token='test-update'))
        removing = op == 'connect' and r['arguments'].get('url') is None
        if removing and not \(disconnectFails ? "True" : "False"):
            (home / 'disconnected').touch()
        if (home / 'disconnected').exists():
            state['remote'] = dict(fetch_urls=[], push_urls=[], fingerprint=None, approved=False)
            state['policies'].update(auto_update=False, auto_push=False)
        package = dict(name='local-copy', path='examples/local-copy', title='Sample package',
                       type='jingyan', summary='A sample with provenance and a local conflict.',
                       author='Example', license='MIT', revision='def', manifest='JINGYAN.md',
                       destination_hash='reviewed-hash')
        preview = dict(fetch_urls=[url], push_urls=[url], branch='main', head='abc', remote_head='def',
                       pending_commits=['abc'], token='test-push')
        outcome = 'skipped'
        if state['git_available'] and not state['setup_needed'] and state['remote']['approved']:
            outcome = 'up_to_date' if not state['status']['behind'] else 'update_available'
            if outcome == 'update_available' and state['policies']['auto_update']:
                outcome = 'updated'
                state['status'].update(head='def', behind=0)
        result = {
            'startup': dict(outcome=outcome, snapshot=state),
            'push_preview': preview,
            'record': dict(committed=True, pushed=False, snapshot=state),
            'push': dict(pushed=True, snapshot=state),
            'browse': dict(url=url, revision='def', packages=[package]),
            'preview': dict(package, text='# Sample'),
            'import': dict(committed=True, pushed=False, snapshot=state),
            'migration_preview': dict(packages=[dict(name='library', type='jingyan', hash='old', conflict=False)]),
            'migrate': dict(committed=True, pushed=False, snapshot=state, backup=str(home / 'backup')),
        }.get(op, state)
        if \(disconnectFails ? "True" : "False") and removing:
            print(json.dumps(dict(version=1, ok=False, error=dict(code='git_failed'))))
        elif \(recordFails ? "True" : "False") and op == 'record':
            print(json.dumps(dict(version=1, ok=False, error=dict(code='staged_changes'))))
        elif \(startupFails ? "True" : "False") and op == 'startup':
            print(json.dumps(dict(version=1, ok=False, error=dict(code='git_failed'))))
        elif \(inspectFails ? "True" : "False") and op == 'inspect':
            print(json.dumps(dict(version=1, ok=False, error=dict(code='invalid_config'))))
        else:
            print(json.dumps(dict(version=1, ok=True, result=result)))
        """.utf8).write(to: script)
    }

    func requests() throws -> [[String: Any]] {
        guard FileManager.default.fileExists(atPath: log.path) else { return [] }
        return try String(contentsOf: log, encoding: .utf8).split(separator: "\n").map {
            try XCTUnwrap(JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any])
        }
    }

    func operations() throws -> [String] { try requests().compactMap { $0["operation"] as? String } }
    func dispose() { try? FileManager.default.removeItem(at: home) }
}

@MainActor
final class RepositoryViewModelTests: XCTestCase {
    func testClearingRemoteWaitsForConfirmationAndCancellationDoesNotMutate() async throws {
        let fixture = try LibraryBridgeFixture()
        defer { fixture.dispose() }
        let model = RepositoryViewModel(bridge: fixture.bridge)
        await model.refresh()
        await model.connect(nil)
        XCTAssertEqual(try fixture.operations(), ["inspect"])
        let request = try XCTUnwrap(model.consent)
        XCTAssertTrue(model.controlsBlocked)
        model.cancel(request)
        await model.disconnect(request)
        XCTAssertNil(model.consent)
        XCTAssertFalse(model.controlsBlocked)
        XCTAssertEqual(try fixture.operations(), ["inspect"])
        XCTAssertEqual(model.snapshot?.remote.fetchUrls, ["https://example.invalid/personal-library.git"])
    }

    func testConfirmedDisconnectUsesSharedCoreOnceAndRefreshesLocalOnlyState() async throws {
        let fixture = try LibraryBridgeFixture(autoUpdate: true)
        defer { fixture.dispose() }
        let model = RepositoryViewModel(bridge: fixture.bridge)
        await model.refresh()
        XCTAssertTrue(model.remoteConnected)
        model.requestDisconnect()
        let request = try XCTUnwrap(model.consent)
        guard case .disconnect = request.choice else { return XCTFail("Expected disconnect review") }
        await model.disconnect(request)
        await model.disconnect(request)
        XCTAssertEqual(try fixture.operations(), ["inspect", "connect"])
        let arguments = try XCTUnwrap(fixture.requests().last?["arguments"] as? [String: Any])
        XCTAssertTrue(arguments["url"] is NSNull)
        XCTAssertEqual(model.noticeKey, "library.disconnect.complete")
        XCTAssertFalse(model.remoteConnected)
        XCTAssertEqual(model.snapshot?.policies.autoUpdate, false)
        XCTAssertEqual(model.snapshot?.policies.autoPush, false)
        XCTAssertEqual(model.snapshot?.status.head, "abc")
        XCTAssertNil(model.consent)
        model.requestDisconnect()
        XCTAssertNil(model.consent)
    }

    func testDisconnectCannotInterruptMutationOrAnotherConsent() async throws {
        let fixture = try LibraryBridgeFixture()
        defer { fixture.dispose() }
        let model = RepositoryViewModel(bridge: fixture.bridge)
        await model.refresh()
        XCTAssertTrue(model.beginLibraryMutation())
        model.requestDisconnect()
        XCTAssertNil(model.consent)
        model.endLibraryMutation()
        await model.requestPush()
        let request = try XCTUnwrap(model.consent)
        model.requestDisconnect()
        XCTAssertEqual(model.consent?.id, request.id)
        await model.disconnect(request)
        XCTAssertEqual(try fixture.operations(), ["inspect", "push_preview"])
    }

    func testFailedDisconnectDoesNotAnnounceSuccessOrDiscardConnectedState() async throws {
        let fixture = try LibraryBridgeFixture(disconnectFails: true)
        defer { fixture.dispose() }
        let model = RepositoryViewModel(bridge: fixture.bridge)
        await model.refresh()
        model.requestDisconnect()
        await model.disconnect(try XCTUnwrap(model.consent))
        XCTAssertEqual(model.error as? PersonalLibraryFailure, PersonalLibraryFailure("git_failed"))
        XCTAssertNil(model.noticeKey)
        XCTAssertTrue(model.remoteConnected)
        XCTAssertFalse(model.controlsBlocked)
        model.requestDisconnect()
        XCTAssertNotNil(model.consent)
    }

    func testStartupFailureInspectsOfflineAndPreservesOriginalErrorWithoutRetry() async throws {
        for inspectFails in [false, true] {
            let fixture = try LibraryBridgeFixture(startupFails: true, inspectFails: inspectFails)
            defer { fixture.dispose() }
            let model = RepositoryViewModel(bridge: fixture.bridge)
            await model.startup()
            await model.startup()
            XCTAssertEqual(try fixture.operations(), ["startup", "inspect"])
            XCTAssertEqual(model.error as? PersonalLibraryFailure, PersonalLibraryFailure("git_failed"))
            XCTAssertEqual(model.snapshot?.status.branch, inspectFails ? nil : "main")
        }
    }

    func testStartupChecksOnlyOnceAndWaitsForExplicitUpdate() async throws {
        let fixture = try LibraryBridgeFixture(behind: 2)
        defer { fixture.dispose() }
        let model = RepositoryViewModel(bridge: fixture.bridge)
        await model.startup()
        await model.startup()
        XCTAssertEqual(try fixture.operations(), ["startup"])
        let request = try XCTUnwrap(model.consent)
        guard case .update = request.choice else { return XCTFail("Expected update review") }
        model.cancel(request)
        await model.update(request)
        XCTAssertEqual(try fixture.operations(), ["startup"])
    }

    func testStartupConsumesSharedUpdatedReceiptAndRefreshesContent() async throws {
        for approved in [true, false] {
            let fixture = try LibraryBridgeFixture(behind: 1, autoUpdate: true, approved: approved)
            defer { fixture.dispose() }
            let model = RepositoryViewModel(bridge: fixture.bridge)
            var refreshes = 0
            model.contentChanged = { refreshes += 1 }
            await model.startup()
            XCTAssertNil(model.consent)
            XCTAssertEqual(try fixture.operations(), ["startup"])
            XCTAssertEqual(refreshes, approved ? 1 : 0)
            XCTAssertEqual(model.snapshot?.status.head, approved ? "def" : "abc")
        }
    }

    func testMissingGitDoesNotCheckOrSetUp() async throws {
        let fixture = try LibraryBridgeFixture(available: false)
        defer { fixture.dispose() }
        let model = RepositoryViewModel(bridge: fixture.bridge)
        await model.startup()
        guard case .missingGit? = model.consent?.choice else { return XCTFail("Expected retry/exit guidance") }
        XCTAssertEqual(try fixture.operations(), ["startup"])
    }

    func testManualCheckReviewsAnInterveningRemoteChangeWithoutNetwork() async throws {
        let fixture = try LibraryBridgeFixture()
        defer { fixture.dispose() }
        let model = RepositoryViewModel(bridge: fixture.bridge)
        await model.refresh()
        try Data().write(to: fixture.home.appendingPathComponent("changed"))
        await model.checkRemote()
        XCTAssertEqual(try fixture.operations(), ["inspect", "inspect"])
        let request = try XCTUnwrap(model.consent)
        guard case .authorize(let reviewed, false, false) = request.choice else {
            return XCTFail("Expected changed endpoint consent")
        }
        XCTAssertEqual(reviewed.remote.fetchUrls, ["https://example.invalid/changed.git"])
        await model.authorize(request)
        XCTAssertEqual(try fixture.operations(), ["inspect", "inspect", "approve_remote", "check"])
    }

    func testAutoUpdateUsesFingerprintOfDisplayedApprovedDestination() async throws {
        let fixture = try LibraryBridgeFixture()
        defer { fixture.dispose() }
        let model = RepositoryViewModel(bridge: fixture.bridge)
        await model.refresh()
        await model.configure("auto_update", enabled: true)
        XCTAssertEqual(try fixture.operations(), ["inspect", "inspect", "configure"])
        let arguments = try XCTUnwrap(fixture.requests().last?["arguments"] as? [String: Any])
        XCTAssertEqual(arguments["fingerprint"] as? String, "test-fingerprint")
    }

    func testEnablingUploadRequiresConsentAndDoesNotPush() async throws {
        let fixture = try LibraryBridgeFixture()
        defer { fixture.dispose() }
        let model = RepositoryViewModel(bridge: fixture.bridge)
        await model.configure("auto_push", enabled: true)
        let request = try XCTUnwrap(model.consent)
        guard case .authorize(_, false, true) = request.choice else { return XCTFail("Expected upload consent") }
        XCTAssertEqual(try fixture.operations(), ["inspect"])
        await model.authorize(request)
        XCTAssertEqual(try fixture.operations(), ["inspect", "approve_remote", "configure"])
        let arguments = try XCTUnwrap(fixture.requests().last?["arguments"] as? [String: Any])
        XCTAssertEqual(arguments["fingerprint"] as? String, "test-fingerprint")
    }

    func testRecordDeletionDoesNotPushAndCannotRememberConsent() async throws {
        let fixture = try LibraryBridgeFixture()
        defer { fixture.dispose() }
        let model = RepositoryViewModel(bridge: fixture.bridge)
        XCTAssertTrue(model.beginLibraryMutation())
        await model.refresh()
        XCTAssertEqual(try fixture.operations(), [])
        await model.record(sourceID: "local", packageNames: ["example"], action: .deletion)
        model.endLibraryMutation()
        XCTAssertEqual(try fixture.operations(), ["record", "push_preview"])
        let request = try XCTUnwrap(model.consent)
        guard case .push(_, false) = request.choice else { return XCTFail("Deletion cannot remember authorization") }
        model.cancel(request)
        await model.push(request, remember: true)
        XCTAssertEqual(try fixture.operations(), ["record", "push_preview"])
    }

    func testMigrationRefreshesLocalContentAndKeepsBackupPath() async throws {
        let fixture = try LibraryBridgeFixture()
        defer { fixture.dispose() }
        let model = RepositoryViewModel(bridge: fixture.bridge)
        var refreshes = 0
        model.contentChanged = { refreshes += 1 }
        await model.requestMigration()
        let request = try XCTUnwrap(model.consent)
        await model.migrate(request, selected: ["library"])
        XCTAssertEqual(refreshes, 1)
        XCTAssertEqual(model.backupURL?.path, fixture.home.appendingPathComponent("backup").path)
        guard case .push(_, false)? = model.consent?.choice else { return XCTFail("Expected separate push review") }
        XCTAssertEqual(try fixture.operations(), ["migration_preview", "migrate", "push_preview"])
    }

    func testStalePushShowsChangedEndpointWithoutCallingNetworkPush() async throws {
        let fixture = try LibraryBridgeFixture(changedRemote: true)
        defer { fixture.dispose() }
        let model = RepositoryViewModel(bridge: fixture.bridge)
        await model.requestPush()
        let request = try XCTUnwrap(model.consent)
        await model.push(request, remember: true)
        XCTAssertEqual(try fixture.operations(), ["push_preview", "inspect"])
        guard case .authorize(let reviewed, false, false)? = model.consent?.choice else {
            return XCTFail("Expected review of the changed endpoint")
        }
        XCTAssertEqual(reviewed.remote.pushUrls, ["https://example.invalid/changed.git"])
    }
}
