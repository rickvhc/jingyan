import Foundation

public enum AgentKind: String, CaseIterable, Codable, Hashable, Sendable {
    case codex
    case claudeCode = "claude-code"
    case workbuddy
    case codebuddy

    public var displayName: String {
        switch self {
        case .codex:
            return "Codex"
        case .claudeCode:
            return "Claude Code"
        case .workbuddy:
            return "WorkBuddy"
        case .codebuddy:
            return "CodeBuddy"
        }
    }

    public func skillTarget(home: URL) -> URL {
        let relativeRoot: String
        switch self {
        case .codex:
            relativeRoot = ".agents/skills"
        case .claudeCode:
            relativeRoot = ".claude/skills"
        case .workbuddy:
            relativeRoot = ".workbuddy/skills"
        case .codebuddy:
            relativeRoot = ".codebuddy/skills"
        }
        return home
            .appendingPathComponent(relativeRoot, isDirectory: true)
            .appendingPathComponent("jingyan", isDirectory: true)
    }

    public func homeMarker(home: URL) -> URL {
        switch self {
        case .codex:
            return home.appendingPathComponent(".agents", isDirectory: true)
        case .claudeCode:
            return home.appendingPathComponent(".claude", isDirectory: true)
        case .workbuddy:
            return home.appendingPathComponent(".workbuddy", isDirectory: true)
        case .codebuddy:
            return home.appendingPathComponent(".codebuddy", isDirectory: true)
        }
    }
}

public enum TargetState: Equatable, Sendable {
    case missing
    case current
    case updateAvailable
    case conflict(String)
}

public struct InstallPreview: Equatable, Sendable {
    public let sourceHash: String
    public let libraryState: TargetState
    public let agentStates: [AgentKind: TargetState]

    public init(
        sourceHash: String,
        libraryState: TargetState,
        agentStates: [AgentKind: TargetState]
    ) {
        self.sourceHash = sourceHash
        self.libraryState = libraryState
        self.agentStates = agentStates
    }

    public var hasInstalledAgent: Bool {
        agentStates.values.contains { state in
            switch state {
            case .current, .updateAvailable:
                return true
            case .missing, .conflict:
                return false
            }
        }
    }
}

public struct InstallOutcome: Equatable, Sendable {
    public let target: URL
    public let status: String
    public let sourceHash: String
    public let backup: URL?

    public init(target: URL, status: String, sourceHash: String, backup: URL?) {
        self.target = target
        self.status = status
        self.sourceHash = sourceHash
        self.backup = backup
    }
}

public enum InstallerError: Error, Equatable, LocalizedError, Sendable {
    case invalidRuntime(String)
    case invalidTarget(String)
    case pathOverlap(String)
    case lockFailed(String)
    case invalidRegistry(String)
    case fileOperation(String)
    case partialFailure(String, [InstallOutcome])

    public var errorDescription: String? {
        switch self {
        case .invalidRuntime(let message):
            return "Invalid bundled Jingyan runtime: \(message)"
        case .invalidTarget(let message):
            return "Invalid installation target: \(message)"
        case .pathOverlap(let message):
            return "Installation paths overlap: \(message)"
        case .lockFailed(let message):
            return "Cannot lock Jingyan installation data: \(message)"
        case .invalidRegistry(let message):
            return "Invalid Jingyan installation registry: \(message)"
        case .fileOperation(let message):
            return "Jingyan installation failed: \(message)"
        case .partialFailure(let message, let outcomes):
            let completed = outcomes.map { outcome in
                var detail = "\(outcome.status): \(outcome.target.path)"
                if let backup = outcome.backup {
                    detail += " (backup: \(backup.path))"
                }
                return detail
            }.joined(separator: "; ")
            return "Installation stopped after completed changes [\(completed)]: \(message)"
        }
    }
}
