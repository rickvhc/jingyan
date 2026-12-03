import Foundation
import JingyanInstallerCore
import SwiftUI

struct RepositoryConsent: Identifiable {
    enum Choice {
        case setup, missingGit, disconnect
        case authorize(PersonalLibrarySnapshot, enableUpdate: Bool, enableUpload: Bool)
        case update(PersonalLibrarySnapshot)
        case push(PersonalLibraryPushPreview, allowRemember: Bool)
        case migration(PersonalLibraryMigration)
    }

    let id = UUID()
    let choice: Choice
}

@MainActor
final class RepositoryViewModel: ObservableObject {
    @Published private(set) var snapshot: PersonalLibrarySnapshot?
    @Published private(set) var busy = false
    @Published private(set) var libraryMutationActive = false
    @Published private(set) var error: Error?
    @Published private(set) var noticeKey: String?
    @Published private(set) var backupURL: URL?
    @Published private(set) var consent: RepositoryConsent?
    @Published var browsePresented = false
    let bridge: PersonalLibraryBridge
    private var started = false
    private var checkApprovalID: UUID?
    private var deferredMigration: PersonalLibraryMigration?
    var contentChanged: (() async -> Void)?

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser, bridge: PersonalLibraryBridge? = nil) {
        self.bridge = bridge ?? PersonalLibraryBridge(home: home)
    }

    var controlsBlocked: Bool { busy || libraryMutationActive || consent != nil || browsePresented }

    var remoteConnected: Bool {
        if let state = snapshot {
            return state.gitAvailable && !state.setupNeeded
                && (!state.remote.fetchUrls.isEmpty || !state.remote.pushUrls.isEmpty)
        }
        return (error as? PersonalLibraryFailure)?.code == "unsupported_remote"
    }

    func requestDisconnect() {
        guard !controlsBlocked, remoteConnected else { return }
        consent = RepositoryConsent(choice: .disconnect)
    }

    func disconnect(_ request: RepositoryConsent) async {
        guard case .disconnect = request.choice, accept(request) else { return }
        await perform {
            snapshot = try await bridge.call("connect", ["url": .null])
            noticeKey = "library.disconnect.complete"
        }
    }

    func beginLibraryMutation() -> Bool {
        guard !controlsBlocked else { return false }
        libraryMutationActive = true
        return true
    }

    func endLibraryMutation() { libraryMutationActive = false }
    func clearFeedback() {
        error = nil
        noticeKey = nil
    }

    func cancel(_ request: RepositoryConsent) {
        guard consent?.id == request.id, !busy else { return }
        consent = nil
        if checkApprovalID == request.id { checkApprovalID = nil }
        if case .authorize = request.choice { presentDeferredMigration() }
    }

    func startup() async {
        guard !started else { return }
        await perform {
            started = true
            let receipt: PersonalLibraryStartup
            do {
                receipt = try await bridge.call("startup")
            } catch {
                await refreshAfterUncertainUpdate(error)
                // One local-only refresh can preserve settings; never retry the startup transfer.
                _ = try? await inspect()
                throw error
            }
            let state = receipt.snapshot
            snapshot = state
            if !state.gitAvailable {
                consent = RepositoryConsent(choice: .missingGit)
            } else if state.setupNeeded {
                consent = RepositoryConsent(choice: .setup)
            } else {
                switch receipt.outcome {
                case .updateAvailable: consent = RepositoryConsent(choice: .update(state))
                case .updated: await announceUpdate()
                case .updateBlocked: throw PersonalLibraryFailure("update_blocked")
                case .upToDate, .skipped: break
                }
            }
        }
    }

    @discardableResult
    private func inspect() async throws -> PersonalLibrarySnapshot {
        do {
            let state: PersonalLibrarySnapshot = try await bridge.call("inspect")
            snapshot = state
            return state
        } catch {
            snapshot = nil
            throw error
        }
    }

    func refresh() async { await perform { try await inspect() } }

    func requestSetup() async {
        await perform {
            let state = try await inspect()
            if !state.gitAvailable { consent = RepositoryConsent(choice: .missingGit) }
            else if state.setupNeeded { consent = RepositoryConsent(choice: .setup) }
        }
    }

    func setup(_ request: RepositoryConsent, url: String?) async {
        guard case .setup = request.choice, consent?.id == request.id else { return }
        await perform(keepingConsent: true) {
            let state: PersonalLibrarySnapshot = try await bridge.call("setup",
                url.map { ["url": .string($0)] } ?? [:])
            snapshot = state
            consent = nil
            await contentChanged?()
            if state.legacyAvailable {
                do { deferredMigration = try await bridge.call("migration_preview") }
                catch { self.error = error }
            }
            if state.remote.fingerprint != nil {
                consent = RepositoryConsent(choice: .authorize(state, enableUpdate: false, enableUpload: false))
            } else {
                presentDeferredMigration()
            }
        }
    }

    func connect(_ url: String?) async {
        guard let url else {
            requestDisconnect()
            return
        }
        await perform {
            let state: PersonalLibrarySnapshot = try await bridge.call("connect", ["url": .string(url)])
            snapshot = state
            if state.remote.fingerprint != nil {
                consent = RepositoryConsent(choice: .authorize(state, enableUpdate: false, enableUpload: false))
            }
        }
    }

    func requestApproval() async {
        await perform {
            let state = try await inspect()
            if state.remote.fingerprint != nil {
                consent = RepositoryConsent(choice: .authorize(state, enableUpdate: false, enableUpload: false))
            }
        }
    }

    func configure(_ key: String, enabled: Bool) async {
        await perform {
            let displayed = snapshot?.remote
            let state = try await inspect()
            guard key != "auto_update" || state.policies.checkOnStartup || !enabled else { return }
            if enabled, key == "auto_push" || (key == "auto_update" &&
                (!state.remote.approved || displayed != state.remote)) {
                guard state.remote.fingerprint != nil else { return }
                consent = RepositoryConsent(choice: .authorize(state, enableUpdate: key == "auto_update",
                                                                 enableUpload: key == "auto_push"))
            } else {
                var arguments: [String: PersonalLibraryArgument] = [key: .bool(enabled)]
                if enabled, key == "auto_update", let fingerprint = state.remote.fingerprint {
                    arguments["fingerprint"] = .string(fingerprint)
                }
                snapshot = try await bridge.call("configure", arguments)
            }
        }
    }

    func authorize(_ request: RepositoryConsent) async {
        guard case .authorize(let reviewed, let update, let upload) = request.choice,
              let fingerprint = reviewed.remote.fingerprint, accept(request) else { return }
        let resumeCheck = checkApprovalID == request.id
        checkApprovalID = nil
        await perform {
            snapshot = try await bridge.call("approve_remote", ["fingerprint": .string(fingerprint)])
            if update || upload {
                snapshot = try await bridge.call("configure", [
                    update ? "auto_update" : "auto_push": .bool(true), "fingerprint": .string(fingerprint)
                ])
            } else if resumeCheck {
                try await check(reviewed)
            } else {
                presentDeferredMigration()
            }
        }
    }

    func checkRemote() async {
        await perform {
            let displayed = snapshot?.remote
            let state = try await inspect()
            guard state.remote.fingerprint != nil else { return }
            guard state.remote.approved, displayed == state.remote else {
                let review = RepositoryConsent(choice: .authorize(state, enableUpdate: false, enableUpload: false))
                checkApprovalID = review.id
                consent = review
                return
            }
            try await check(state)
        }
    }

    private func check(_ state: PersonalLibrarySnapshot) async throws {
        guard let fingerprint = state.remote.fingerprint else { return }
        let checked: PersonalLibrarySnapshot = try await bridge.call("check", ["fingerprint": .string(fingerprint)])
        snapshot = checked
        guard checked.status.behind > 0 else { return }
        guard !checked.status.dirty, checked.status.ahead == 0 else {
            throw PersonalLibraryFailure("update_blocked")
        }
        consent = RepositoryConsent(choice: .update(checked))
    }

    func update(_ request: RepositoryConsent) async {
        guard case .update(let checked) = request.choice, accept(request) else { return }
        await perform { try await applyUpdate(checked) }
    }

    private func applyUpdate(_ checked: PersonalLibrarySnapshot) async throws {
        guard let fingerprint = checked.remote.fingerprint, let token = checked.status.token else { return }
        do {
            snapshot = try await bridge.call("update", ["fingerprint": .string(fingerprint), "token": .string(token)])
            await announceUpdate()
        } catch {
            await refreshAfterUncertainUpdate(error)
            throw error
        }
    }

    private func announceUpdate() async {
        noticeKey = "repositories.sync.complete"
        await contentChanged?()
    }

    private func refreshAfterUncertainUpdate(_ error: Error) async {
        guard let failure = error as? PersonalLibraryFailure,
              ["updated_status_unavailable", "update_recovery_required"].contains(failure.code) else { return }
        snapshot = nil
        await contentChanged?()
    }

    func requestPush() async { await perform { try await preparePush(allowRemember: true) } }

    private func preparePush(allowRemember: Bool) async throws {
        let preview: PersonalLibraryPushPreview = try await bridge.call("push_preview")
        if !preview.pendingCommits.isEmpty {
            consent = RepositoryConsent(choice: .push(preview, allowRemember: allowRemember))
        } else if noticeKey == nil {
            noticeKey = "library.push.empty"
        }
    }

    func push(_ request: RepositoryConsent, remember: Bool) async {
        guard case .push(let preview, let allowRemember) = request.choice, accept(request) else { return }
        await perform {
            do {
                let state = try await inspect()
                guard state.remote.fetchUrls == preview.fetchUrls, state.remote.pushUrls == preview.pushUrls else {
                    if state.remote.fingerprint != nil {
                        consent = RepositoryConsent(choice: .authorize(state, enableUpdate: false, enableUpload: false))
                    }
                    error = PersonalLibraryFailure("stale_remote")
                    return
                }
                let receipt: PersonalLibraryReceipt = try await bridge.call("push",
                    ["token": .string(preview.token), "consent": .bool(true),
                     "remember": .bool(allowRemember && remember)])
                applyReceipt(receipt)
            } catch let failure as PersonalLibraryFailure where ["stale_remote", "stale_snapshot"].contains(failure.code) {
                _ = try await inspect()
                if snapshot?.remote.fingerprint != nil { try await preparePush(allowRemember: false) }
                error = failure
            }
        }
    }

    func record(sourceID: String, packageNames: [String], action: RepositoryAction) async {
        guard sourceID == "local", !packageNames.isEmpty else { return }
        await perform(allowLibraryMutation: true) {
            noticeKey = "repositories.saved.pending"
            let receipt: PersonalLibraryReceipt = try await bridge.call("record",
                ["packages": .strings(packageNames), "action": .string(action.rawValue)])
            applyReceipt(receipt)
            if !receipt.pushed, receipt.warning == nil, let state = receipt.snapshot,
               state.remote.fingerprint != nil, !state.status.pendingCommits.isEmpty {
                try await preparePush(allowRemember: action != .deletion)
            }
        }
    }

    func requestMigration() async { await perform { try await prepareMigration() } }

    private func prepareMigration() async throws {
        let result: PersonalLibraryMigration = try await bridge.call("migration_preview")
        consent = RepositoryConsent(choice: .migration(result))
    }

    private func presentDeferredMigration() {
        guard let migration = deferredMigration else { return }
        deferredMigration = nil
        consent = RepositoryConsent(choice: .migration(migration))
    }

    func migrate(_ request: RepositoryConsent, selected: Set<String>) async {
        guard case .migration(let migration) = request.choice, !selected.isEmpty, accept(request) else { return }
        await perform {
            let hashes = Dictionary(uniqueKeysWithValues: migration.packages.compactMap {
                !$0.conflict && selected.contains($0.name) ? ($0.name, $0.hash) : nil
            })
            guard !hashes.isEmpty else { return }
            let receipt: PersonalLibraryReceipt = try await bridge.call("migrate",
                ["packages": .strings(hashes.keys.sorted()), "hashes": .map(hashes)])
            applyReceipt(receipt)
            noticeKey = "repositories.migration.complete"
            await contentChanged?()
            if receipt.warning == nil, let state = receipt.snapshot,
               state.remote.fingerprint != nil, !state.status.pendingCommits.isEmpty {
                try await preparePush(allowRemember: false)
            }
        }
    }

    func externalImportCompleted(_ receipt: PersonalLibraryReceipt) async {
        browsePresented = false
        await perform {
            applyReceipt(receipt)
            await contentChanged?()
            if !receipt.pushed, receipt.warning == nil, let state = receipt.snapshot,
               state.remote.fingerprint != nil, !state.status.pendingCommits.isEmpty {
                try await preparePush(allowRemember: true)
            }
        }
    }

    private func applyReceipt(_ receipt: PersonalLibraryReceipt) {
        snapshot = receipt.snapshot
        if let backup = receipt.backup { backupURL = URL(fileURLWithPath: backup) }
        noticeKey = receipt.pushed ? "repositories.push.complete" : "repositories.saved.local"
        if let warning = receipt.warning { error = PersonalLibraryFailure(warning) }
    }

    private func accept(_ request: RepositoryConsent) -> Bool {
        guard !busy, !libraryMutationActive, !browsePresented, consent?.id == request.id else { return false }
        consent = nil
        return true
    }

    private func perform(allowLibraryMutation: Bool = false, keepingConsent: Bool = false,
                         _ operation: () async throws -> Void) async {
        guard !Task.isCancelled, !busy, !browsePresented, consent == nil || keepingConsent,
              allowLibraryMutation || !libraryMutationActive else { return }
        busy = true
        error = nil
        noticeKey = nil
        defer { busy = false }
        do {
            try await operation()
        } catch is CancellationError {
            return
        } catch {
            if let failure = error as? PersonalLibraryFailure,
               ["stale_remote", "stale_snapshot", "approval_required", "unsupported_remote"].contains(failure.code) {
                snapshot = nil
                _ = try? await inspect()
            }
            self.error = error
        }
    }

    nonisolated static func background<Value: Sendable>(
        _ operation: @escaping @Sendable () throws -> Value
    ) async throws -> Value {
        try await Task.detached(priority: .userInitiated, operation: operation).value
    }
}
