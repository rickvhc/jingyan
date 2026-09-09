import Foundation

public struct InstallerService: Sendable {
    private let beforeRegistryWrite: @Sendable () throws -> Void

    public init() {
        self.beforeRegistryWrite = {}
    }

    init(beforeRegistryWrite: @escaping @Sendable () throws -> Void) {
        self.beforeRegistryWrite = beforeRegistryWrite
    }

    public func preview(source: URL, home: URL) throws -> InstallPreview {
        let sourcePackage = try RuntimePackage(url: source)
        let canonicalHome = home.standardizedFileURL.resolvingSymlinksInPath()
        let library = canonicalHome.appendingPathComponent(
            ".jingyan/jingyan",
            isDirectory: true
        )
        var agentStates: [AgentKind: TargetState] = [:]
        for agent in AgentKind.allCases {
            agentStates[agent] = try state(
                of: agent.skillTarget(home: canonicalHome),
                expectedHash: sourcePackage.hash
            )
        }
        return InstallPreview(
            sourceHash: sourcePackage.hash,
            libraryState: try state(of: library, expectedHash: sourcePackage.hash),
            agentStates: agentStates
        )
    }

    public func install(
        source: URL,
        home: URL,
        agents: Set<AgentKind>,
        now: Date = Date()
    ) throws -> [InstallOutcome] {
        let sourcePackage = try RuntimePackage(url: source)
        let canonicalHome = home.standardizedFileURL.resolvingSymlinksInPath()
        let libraryRoot = canonicalHome.appendingPathComponent(
            ".jingyan",
            isDirectory: true
        )
        let libraryTarget = libraryRoot.appendingPathComponent(
            "jingyan",
            isDirectory: true
        )
        try rejectOverlap(sourcePackage.url, libraryTarget)

        let registryURL = libraryRoot.appendingPathComponent(".installations.json")
        let lockURL = libraryRoot.appendingPathComponent(".installations.json.lock")
        return try FileLock.withExclusiveLock(at: lockURL) {
            var registry = try InstallationRegistry(url: registryURL)
            var outcomes: [InstallOutcome] = []

            do {
                let selectedAgents = AgentKind.allCases.filter(agents.contains)
                let targets = [libraryTarget] + selectedAgents.map {
                    $0.skillTarget(home: canonicalHome)
                }
                try preflight(targets: targets, source: sourcePackage.url)

                let libraryOutcome = try installOne(
                    source: sourcePackage,
                    target: libraryTarget,
                    now: now
                )
                outcomes.append(libraryOutcome)
                try record(
                    outcome: libraryOutcome,
                    source: sourcePackage.url,
                    agent: "custom",
                    now: now,
                    registry: &registry
                )

                let publishedPackage = try RuntimePackage(url: libraryTarget)
                guard publishedPackage.hash == sourcePackage.hash else {
                    throw InstallerError.fileOperation(
                        "published library failed verification: \(libraryTarget.path)"
                    )
                }

                for agent in selectedAgents {
                    let outcome = try installOne(
                        source: publishedPackage,
                        target: agent.skillTarget(home: canonicalHome),
                        now: now
                    )
                    outcomes.append(outcome)
                    try record(
                        outcome: outcome,
                        source: publishedPackage.url,
                        agent: agent.rawValue,
                        now: now,
                        registry: &registry
                    )
                }
                return outcomes
            } catch {
                guard !outcomes.isEmpty else { throw error }
                if case InstallerError.partialFailure(_, _) = error {
                    throw error
                }
                throw InstallerError.partialFailure(error.localizedDescription, outcomes)
            }
        }
    }

    private func state(of target: URL, expectedHash: String) throws -> TargetState {
        switch try pathKind(at: target) {
        case .missing:
            return .missing
        case .symbolicLink:
            return .conflict("Target is a symbolic link")
        case .directory:
            do {
                let package = try RuntimePackage(url: target)
                return package.hash == expectedHash ? .current : .updateAvailable
            } catch {
                return .conflict(error.localizedDescription)
            }
        case .regularFile, .other:
            return .conflict("Target is not a directory")
        }
    }

    private func preflight(targets: [URL], source: URL) throws {
        for (index, target) in targets.enumerated() {
            try rejectOverlap(source, target)
            for other in targets.dropFirst(index + 1) {
                try rejectOverlap(target, other)
            }
            switch try pathKind(at: target) {
            case .missing:
                continue
            case .directory:
                do {
                    _ = try RuntimePackage(url: target)
                } catch {
                    throw InstallerError.invalidTarget(
                        "existing target is not a valid Jingyan Skill: \(target.path)"
                    )
                }
            case .symbolicLink:
                throw InstallerError.invalidTarget(
                    "target cannot be a symbolic link: \(target.path)"
                )
            case .regularFile, .other:
                throw InstallerError.invalidTarget(
                    "target is not a directory: \(target.path)"
                )
            }
        }
    }

    private func installOne(
        source: RuntimePackage,
        target: URL,
        now: Date
    ) throws -> InstallOutcome {
        let fileManager = FileManager.default
        let canonicalTarget = target.standardizedFileURL
        try rejectOverlap(source.url, canonicalTarget)
        let initialKind = try pathKind(at: canonicalTarget)
        guard initialKind != .symbolicLink else {
            throw InstallerError.invalidTarget(
                "target cannot be a symbolic link: \(canonicalTarget.path)"
            )
        }
        guard initialKind == .missing || initialKind == .directory else {
            throw InstallerError.invalidTarget(
                "target is not a directory: \(canonicalTarget.path)"
            )
        }

        let parent = canonicalTarget.deletingLastPathComponent()
        do {
            try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        } catch {
            throw InstallerError.fileOperation(
                "cannot create target directory \(parent.path): \(error.localizedDescription)"
            )
        }
        let staging = parent.appendingPathComponent(
            ".\(canonicalTarget.lastPathComponent).install-\(UUID().uuidString)",
            isDirectory: true
        )
        defer { try? fileManager.removeItem(at: staging) }

        try source.copy(to: staging)
        let stagedPackage = try RuntimePackage(url: staging)
        let sourceRecheck = try RuntimePackage(url: source.url)
        guard stagedPackage.hash == source.hash, sourceRecheck.hash == source.hash else {
            throw InstallerError.fileOperation(
                "Skill source changed during staging; retry the installation"
            )
        }

        let recheckedKind = try pathKind(at: canonicalTarget)
        guard recheckedKind == initialKind else {
            throw InstallerError.invalidTarget(
                "target changed during installation: \(canonicalTarget.path)"
            )
        }
        let targetHash: String?
        if initialKind == .directory {
            do {
                targetHash = try RuntimePackage(url: canonicalTarget).hash
            } catch {
                throw InstallerError.invalidTarget(
                    "existing target is not a valid Jingyan Skill: \(canonicalTarget.path)"
                )
            }
        } else {
            targetHash = nil
        }

        if targetHash == source.hash {
            guard try RuntimePackage(url: source.url).hash == source.hash,
                  try RuntimePackage(url: canonicalTarget).hash == source.hash else {
                throw InstallerError.invalidTarget(
                    "source or target changed during installation"
                )
            }
            return InstallOutcome(
                target: canonicalTarget,
                status: "unchanged",
                sourceHash: source.hash,
                backup: nil
            )
        }

        guard try RuntimePackage(url: source.url).hash == source.hash else {
            throw InstallerError.fileOperation(
                "Skill source changed during installation; retry the installation"
            )
        }
        if initialKind == .directory {
            guard try pathKind(at: canonicalTarget) == .directory,
                  try RuntimePackage(url: canonicalTarget).hash == targetHash else {
                throw InstallerError.invalidTarget(
                    "target changed during installation: \(canonicalTarget.path)"
                )
            }
            let backup = try nextBackupPath(for: canonicalTarget, now: now)
            do {
                try fileManager.moveItem(at: canonicalTarget, to: backup)
                do {
                    try fileManager.moveItem(at: staging, to: canonicalTarget)
                } catch {
                    try? fileManager.moveItem(at: backup, to: canonicalTarget)
                    throw error
                }
            } catch {
                throw InstallerError.fileOperation(
                    "cannot replace \(canonicalTarget.path): \(error.localizedDescription)"
                )
            }
            return InstallOutcome(
                target: canonicalTarget,
                status: "updated",
                sourceHash: source.hash,
                backup: backup
            )
        }

        guard try pathKind(at: canonicalTarget) == .missing else {
            throw InstallerError.invalidTarget(
                "target appeared during installation: \(canonicalTarget.path)"
            )
        }
        do {
            try fileManager.moveItem(at: staging, to: canonicalTarget)
        } catch {
            throw InstallerError.fileOperation(
                "cannot publish \(canonicalTarget.path): \(error.localizedDescription)"
            )
        }
        return InstallOutcome(
            target: canonicalTarget,
            status: "installed",
            sourceHash: source.hash,
            backup: nil
        )
    }

    private func record(
        outcome: InstallOutcome,
        source: URL,
        agent: String,
        now: Date,
        registry: inout InstallationRegistry
    ) throws {
        let record: [String: Any] = [
            "name": "jingyan",
            "agent": agent,
            "scope": "user",
            "target": outcome.target.path,
            "source": source.path,
            "source_hash": outcome.sourceHash,
            "installed_at": Self.isoTimestamp(now),
        ]
        try registry.upsert(record: record)
        try beforeRegistryWrite()
        try registry.writeAtomically()
    }

    private func rejectOverlap(_ first: URL, _ second: URL) throws {
        let firstPath = try canonicalPath(first)
        let secondPath = try canonicalPath(second)
        let overlaps = firstPath == secondPath
            || firstPath.hasPrefix(secondPath + "/")
            || secondPath.hasPrefix(firstPath + "/")
        if overlaps {
            throw InstallerError.pathOverlap("\(firstPath) and \(secondPath)")
        }
    }

    private func canonicalPath(_ url: URL) throws -> String {
        var existingAncestor = url.standardizedFileURL
        var missingComponents: [String] = []
        while try pathKind(at: existingAncestor) == .missing,
              existingAncestor.path != "/" {
            missingComponents.insert(existingAncestor.lastPathComponent, at: 0)
            existingAncestor.deleteLastPathComponent()
        }

        var canonical = existingAncestor.resolvingSymlinksInPath()
        for component in missingComponents {
            canonical.appendPathComponent(component)
        }
        return canonical.standardizedFileURL.path
    }

    private func nextBackupPath(for target: URL, now: Date) throws -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmssSSSSSS'Z'"
        let baseName = ".\(target.lastPathComponent).backup-\(formatter.string(from: now))"
        var candidate = target.deletingLastPathComponent().appendingPathComponent(baseName)
        var suffix = 2
        while try pathKind(at: candidate) != .missing {
            candidate = target.deletingLastPathComponent().appendingPathComponent(
                "\(baseName)-\(suffix)"
            )
            suffix += 1
        }
        return candidate
    }

    private static func isoTimestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}
