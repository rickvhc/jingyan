import AppKit
import JingyanInstallerCore
import Foundation
import SwiftUI

@MainActor
final class InstallerViewModel: ObservableObject {
    @Published var selectedAgents: Set<AgentKind>
    @Published private(set) var preview: InstallPreview?
    @Published private(set) var outcomes: [InstallOutcome] = []
    @Published private(set) var isWorking = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasRefreshed = false

    let home: URL
    let source: URL?

    private let service: InstallerService

    init(
        service: InstallerService = InstallerService(),
        bundle: Bundle = .main,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) {
        self.service = service
        self.home = home.standardizedFileURL
        self.source = bundle.resourceURL?.appendingPathComponent(
            "jingyan",
            isDirectory: true
        )

        var detected: Set<AgentKind> = [.codex]
        for agent in AgentKind.allCases where agent != .codex {
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(
                atPath: agent.homeMarker(home: self.home).path,
                isDirectory: &isDirectory
            ), isDirectory.boolValue {
                detected.insert(agent)
            }
        }
        self.selectedAgents = detected
    }

    var sourceHash: String {
        guard let hash = preview?.sourceHash else { return "—" }
        return String(hash.prefix(12)) + "…"
    }

    var canInstall: Bool {
        guard !isWorking, !selectedAgents.isEmpty, let preview else { return false }
        if case .conflict = preview.libraryState {
            return false
        }
        return !selectedAgents.contains { agent in
            if case .conflict = preview.agentStates[agent] {
                return true
            }
            return false
        }
    }

    var hasUpdate: Bool {
        guard let preview else { return false }
        if preview.libraryState == .updateAvailable {
            return true
        }
        return selectedAgents.contains {
            preview.agentStates[$0] == .updateAvailable
        }
    }

    var hasInstalledAgent: Bool {
        preview?.hasInstalledAgent == true
    }

    var libraryURL: URL {
        home.appendingPathComponent(".jingyan/jingyan", isDirectory: true)
    }

    func refresh() {
        guard !isWorking else { return }
        defer { hasRefreshed = true }
        errorMessage = nil
        guard let source else {
            preview = nil
            errorMessage = localized("error.missing_runtime")
            return
        }
        do {
            preview = try service.preview(source: source, home: home)
        } catch {
            preview = nil
            errorMessage = localized("error.prefix") + error.localizedDescription
        }
    }

    func install() {
        guard canInstall, let source else { return }
        let selected = selectedAgents
        let service = service
        let home = home
        isWorking = true
        errorMessage = nil
        outcomes = []

        Task {
            do {
                let installed = try await Task.detached(priority: .userInitiated) {
                    try service.install(source: source, home: home, agents: selected)
                }.value
                outcomes = installed
                preview = try service.preview(source: source, home: home)
            } catch {
                if case InstallerError.partialFailure(_, let completed) = error {
                    outcomes = completed
                }
                errorMessage = localized("error.prefix") + error.localizedDescription
                preview = try? service.preview(source: source, home: home)
            }
            isWorking = false
        }
    }

    func revealInstallation() {
        guard FileManager.default.fileExists(atPath: libraryURL.path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([libraryURL])
    }

    func state(for agent: AgentKind) -> TargetState {
        preview?.agentStates[agent] ?? .missing
    }

    func stateLabel(_ state: TargetState) -> String {
        switch state {
        case .missing:
            return localized("state.missing")
        case .current:
            return localized("state.current")
        case .updateAvailable:
            return localized("state.update")
        case .conflict:
            return localized("state.conflict")
        }
    }

    func stateDetail(_ state: TargetState) -> String? {
        guard case .conflict(let message) = state else { return nil }
        return message
    }

    func stateSymbol(_ state: TargetState) -> String {
        switch state {
        case .missing:
            return "circle.dashed"
        case .current:
            return "checkmark.circle.fill"
        case .updateAvailable:
            return "arrow.triangle.2.circlepath.circle.fill"
        case .conflict:
            return "exclamationmark.triangle.fill"
        }
    }

    func relativeRoot(for agent: AgentKind) -> String {
        agent.skillTarget(home: home)
            .deletingLastPathComponent()
            .path
            .replacingOccurrences(of: home.path, with: "~")
    }

    func outcomeLabel(_ outcome: InstallOutcome) -> String {
        switch outcome.status {
        case "installed":
            return localized("result.installed")
        case "updated":
            return localized("result.updated")
        default:
            return localized("result.unchanged")
        }
    }

    private func localized(_ key: String) -> String {
        JingyanAppLanguage.stored.localized(key)
    }
}
