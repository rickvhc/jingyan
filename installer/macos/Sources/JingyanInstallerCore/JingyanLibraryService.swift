import CryptoKit
import Foundation

public struct JingyanLibraryService: Sendable {
    private let trashResource: @Sendable (URL) throws -> URL
    private let moveResource: @Sendable (URL, URL) throws -> Void

    public init() {
        self.init(trashResource: { try Self.moveToSystemTrash($0) })
    }

    init(
        trashResource: @escaping @Sendable (URL) throws -> URL,
        moveResource: @escaping @Sendable (URL, URL) throws -> Void = {
            try FileManager.default.moveItem(at: $0, to: $1)
        }
    ) {
        self.trashResource = trashResource
        self.moveResource = moveResource
    }

    public func snapshot(home: URL) throws -> JingyanLibrarySnapshot {
        let canonicalHome = home.standardizedFileURL.resolvingSymlinksInPath()
        let root = canonicalHome.appendingPathComponent(".jingyan")
        if try pathKind(at: root) == .directory {
            return try FileLock.withExistingSharedLock(at: root.appendingPathComponent(".library.lock")) {
                try snapshotUnlocked(home: canonicalHome)
            }
        }
        return try snapshotUnlocked(home: canonicalHome)
    }

    /// Read-only recovery view that never reads repository configuration or configured checkouts.
    public func legacySnapshot(home: URL) throws -> JingyanLibrarySnapshot {
        let root = home.standardizedFileURL.resolvingSymlinksInPath().appendingPathComponent(".jingyan")
        let source = JingyanSource(id: "global", kind: .global, name: "Global", root: root,
                                   available: try sourceAvailable(root))
        let resources = source.available ? try documents(in: source) : []
        return JingyanLibrarySnapshot(sources: resources.isEmpty ? [] : [source], documents: resources)
    }

    private func snapshotUnlocked(home: URL) throws -> JingyanLibrarySnapshot {
        let canonicalHome = home.standardizedFileURL.resolvingSymlinksInPath()
        let globalRoot = canonicalHome.appendingPathComponent(".jingyan", isDirectory: true)
        var sources = [JingyanSource(
            id: "global",
            kind: .global,
            name: "Global",
            root: globalRoot,
            available: try sourceAvailable(globalRoot)
        )]
        sources.append(contentsOf: try projectSources(globalRoot: globalRoot))
        let checkout = globalRoot.appendingPathComponent(".library", isDirectory: true)
        if try pathKind(at: checkout) == .directory,
           try pathKind(at: checkout.appendingPathComponent(".git")) == .directory {
            sources.append(JingyanSource(id: "personal", kind: .global, name: "Personal Library",
                root: checkout, available: true, repositoryID: "local"))
        }

        var resources: [JingyanDocument] = []
        for source in sources where source.available {
            resources.append(contentsOf: try documents(in: source))
        }
        if !resources.contains(where: { $0.source.id == "global" }) {
            sources.removeAll { $0.id == "global" }
        }
        resources.sort { left, right in
            if left.sortDate != right.sortDate {
                return left.sortDate > right.sortDate
            }
            let comparison = left.title.localizedStandardCompare(right.title)
            if comparison == .orderedSame {
                return left.manifestURL.path < right.manifestURL.path
            }
            return comparison == .orderedAscending
        }
        return JingyanLibrarySnapshot(sources: sources, documents: resources)
    }

    public func importArchive(
        from archiveURL: URL,
        to source: JingyanSource,
        replacing approvedConflicts: [JingyanImportConflict] = []
    ) throws -> [JingyanDocument] {
        let selectedArchive = archiveURL.standardizedFileURL
        guard selectedArchive.pathExtension.lowercased() == "zip" else {
            throw JingyanLibraryError.invalidDocument(
                "import archive must use the .zip extension: \(selectedArchive.path)"
            )
        }
        guard try pathKind(at: selectedArchive) == .regularFile else {
            throw JingyanLibraryError.invalidDocument(
                "import archive must be a real ZIP file: \(selectedArchive.path)"
            )
        }

        let operationRoot = FileManager.default.temporaryDirectory.appendingPathComponent(
            "jingyan-import-archive-\(UUID().uuidString)",
            isDirectory: true
        )
        let extractedRoot = operationRoot.appendingPathComponent("packages", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: operationRoot) }

        do {
            try FileManager.default.createDirectory(
                at: extractedRoot,
                withIntermediateDirectories: true
            )
            try ZipArchiveTool.extract(selectedArchive, to: extractedRoot)
            let packages = try FileManager.default.contentsOfDirectory(
                at: extractedRoot,
                includingPropertiesForKeys: nil
            ).sorted { $0.lastPathComponent < $1.lastPathComponent }
            guard !packages.isEmpty else {
                throw JingyanLibraryError.invalidDocument("import archive is empty")
            }
            for package in packages {
                guard !package.lastPathComponent.hasPrefix("."),
                      try pathKind(at: package) == .directory else {
                    throw JingyanLibraryError.invalidDocument(
                        "ZIP root must contain only visible resource package directories"
                    )
                }
            }
            return try importResources(from: packages, to: source, replacing: approvedConflicts)
        } catch {
            throw libraryError(error, path: selectedArchive.path)
        }
    }

    @discardableResult
    public func exportArchive(
        _ documents: [JingyanDocument],
        to archiveURL: URL
    ) throws -> URL {
        guard !documents.isEmpty else {
            throw JingyanLibraryError.invalidDocument("select at least one resource to export")
        }
        let selectedArchive = archiveURL.standardizedFileURL
        if managedRoot(for: selectedArchive) != nil { throw RepositoryError.readOnly(selectedArchive.path) }
        let archiveName = selectedArchive.lastPathComponent
        guard !archiveName.isEmpty,
              !archiveName.hasPrefix("."),
              selectedArchive.pathExtension.lowercased() == "zip" else {
            throw JingyanLibraryError.invalidDocument(
                "export archive must be a visible .zip file: \(selectedArchive.path)"
            )
        }
        let destinationDirectory = selectedArchive.deletingLastPathComponent()
            .resolvingSymlinksInPath()
        guard try pathKind(at: destinationDirectory) == .directory else {
            throw JingyanLibraryError.invalidSource(
                "export destination must be a real directory: \(destinationDirectory.path)"
            )
        }
        let target = destinationDirectory.appendingPathComponent(archiveName)
        guard try pathKind(at: target) == .missing else {
            throw JingyanLibraryError.alreadyExists(target.path)
        }
        for document in documents {
            try rejectOverlap(document.packageURL, target)
        }
        try withExportDestinationLock(destinationDirectory) {}

        let operationRoot = FileManager.default.temporaryDirectory.appendingPathComponent(
            "jingyan-export-archive-\(UUID().uuidString)",
            isDirectory: true
        )
        let packageRoot = operationRoot.appendingPathComponent("packages", isDirectory: true)
        let stagedArchive = destinationDirectory.appendingPathComponent(
            ".\(archiveName).jingyan-\(UUID().uuidString).zip"
        )
        defer {
            try? FileManager.default.removeItem(at: operationRoot)
            try? FileManager.default.removeItem(at: stagedArchive)
        }

        do {
            try FileManager.default.createDirectory(
                at: packageRoot,
                withIntermediateDirectories: true
            )
            _ = try exportResources(documents, to: packageRoot)
            return try withExportDestinationLock(destinationDirectory) {
                try ZipArchiveTool.create(fromContentsOf: packageRoot, at: stagedArchive)
                guard try pathKind(at: stagedArchive) == .regularFile else {
                    throw JingyanLibraryError.fileOperation(
                        "ZIP creation produced no archive: \(target.path)"
                    )
                }
                guard try pathKind(at: target) == .missing else {
                    throw JingyanLibraryError.alreadyExists(target.path)
                }
                try FileManager.default.moveItem(at: stagedArchive, to: target)
                return target
            }
        } catch {
            throw libraryError(error, path: target.path)
        }
    }

    public func importResource(
        from packageURL: URL,
        to source: JingyanSource,
        replacing approvedConflicts: [JingyanImportConflict] = []
    ) throws -> JingyanDocument {
        guard let imported = try importResources(
            from: [packageURL],
            to: source,
            replacing: approvedConflicts
        ).first else {
            throw JingyanLibraryError.fileOperation("import produced no package")
        }
        return imported
    }

    public func importResources(
        from packageURLs: [URL],
        to source: JingyanSource,
        replacing approvedConflicts: [JingyanImportConflict] = []
    ) throws -> [JingyanDocument] {
        guard !packageURLs.isEmpty else {
            throw JingyanLibraryError.invalidDocument(
                "select at least one resource to import"
            )
        }
        guard source.available else {
            throw JingyanLibraryError.invalidSource(
                "source is unavailable: \(source.root.path)"
            )
        }
        let packages = try packageURLs.map { packageURL in
            let package = packageURL.standardizedFileURL.resolvingSymlinksInPath()
            let packageName = package.lastPathComponent
            try validatePackageName(packageName)
            guard try pathKind(at: package) == .directory else {
                throw JingyanLibraryError.invalidDocument(
                    "import package must be a real directory: \(package.path)"
                )
            }
            try rejectOverlap(package, source.root)
            guard try document(in: package, source: source) != nil else {
                throw JingyanLibraryError.invalidDocument(
                    "package must contain one valid JINGYAN.md or SKILL.md: \(package.path)"
                )
            }
            return package
        }
        let packageNames = packages.map(\.lastPathComponent)
        guard Set(packageNames).count == packageNames.count else {
            throw JingyanLibraryError.alreadyExists(
                "selected resources contain duplicate package names"
            )
        }
        let initialFingerprints = try packages.map(packageFingerprint)

        return try withLibraryLock(
            source: source,
            createParentDirectories: source.kind == .global,
            writable: true
        ) {
            try prepareSource(source)
            let targets = packageNames.map { packageName in
                source.root.appendingPathComponent(packageName, isDirectory: true)
            }
            _ = try approvedImportConflicts(
                targets: targets,
                incomingFingerprints: initialFingerprints,
                source: source,
                approved: approvedConflicts
            )
            let transactionRoot = managedRoot(for: source.root) ?? source.root
            let stagingRoot = transactionRoot.appendingPathComponent(
                ".jingyan-import-\(UUID().uuidString)",
                isDirectory: true
            )
            let backupRoot = transactionRoot.appendingPathComponent(
                ".jingyan-import-backup-\(UUID().uuidString)",
                isDirectory: true
            )
            var preserveBackup = false
            defer {
                try? FileManager.default.removeItem(at: stagingRoot)
                if !preserveBackup {
                    try? FileManager.default.removeItem(at: backupRoot)
                }
            }
            var movedTargets: [URL] = []
            var backups: [(target: URL, backup: URL)] = []

            do {
                try FileManager.default.createDirectory(
                    at: stagingRoot,
                    withIntermediateDirectories: false
                )
                for (index, package) in packages.enumerated() {
                    let stagingPackage = stagingRoot.appendingPathComponent(
                        package.lastPathComponent,
                        isDirectory: true
                    )
                    try FileManager.default.copyItem(at: package, to: stagingPackage)
                    let copiedFingerprint = try packageFingerprint(stagingPackage)
                    guard copiedFingerprint == initialFingerprints[index] else {
                        throw JingyanLibraryError.changedOnDisk(package.path)
                    }
                    guard try document(in: stagingPackage, source: source) != nil else {
                        throw JingyanLibraryError.invalidDocument(
                            "copied package failed validation: \(package.path)"
                        )
                    }
                }

                for (index, package) in packages.enumerated() {
                    let finalFingerprint = try packageFingerprint(package)
                    guard finalFingerprint == initialFingerprints[index] else {
                        throw JingyanLibraryError.changedOnDisk(package.path)
                    }
                }
                let conflicts = try approvedImportConflicts(
                    targets: targets,
                    incomingFingerprints: initialFingerprints,
                    source: source,
                    approved: approvedConflicts
                )
                if !conflicts.isEmpty {
                    try FileManager.default.createDirectory(
                        at: backupRoot,
                        withIntermediateDirectories: false
                    )
                }
                for conflict in conflicts {
                    let current = try importConflicts(
                        targets: [conflict.targetURL],
                        incomingFingerprints: [conflict.incomingFingerprint],
                        source: source
                    )
                    guard current == [conflict] else {
                        throw ImportTransactionError.conflictsChanged
                    }
                    let backup = backupRoot.appendingPathComponent(conflict.packageName, isDirectory: true)
                    try moveResource(conflict.targetURL, backup)
                    backups.append((target: conflict.targetURL, backup: backup))
                    guard try packageFingerprint(backup) == conflict.existingFingerprint else {
                        throw ImportTransactionError.conflictsChanged
                    }
                }
                for (package, target) in zip(packages, targets) {
                    guard try pathKind(at: target) == .missing else {
                        throw ImportTransactionError.conflictsChanged
                    }
                    let stagingPackage = stagingRoot.appendingPathComponent(
                        package.lastPathComponent,
                        isDirectory: true
                    )
                    try moveResource(stagingPackage, target)
                    movedTargets.append(target)
                }

                return try zip(targets, initialFingerprints).map { target, expectedFingerprint in
                    guard let imported = try document(in: target, source: source),
                          try packageFingerprint(target) == expectedFingerprint else {
                        throw JingyanLibraryError.invalidDocument(
                            "imported package failed validation: \(target.path)"
                        )
                    }
                    return imported
                }
            } catch {
                let rollbackFailures = rollbackImportedTargets(
                    movedTargets,
                    expectedFingerprints: initialFingerprints,
                    backups: backups
                )
                if !rollbackFailures.isEmpty {
                    preserveBackup = true
                    throw JingyanLibraryError.fileOperation(
                        "batch import failed and rollback failed: "
                            + rollbackFailures.joined(separator: ", ")
                            + ". Recovery copies remain at \(backupRoot.path)"
                    )
                }
                if error is ImportTransactionError {
                    let conflicts = try importConflicts(
                        targets: targets,
                        incomingFingerprints: initialFingerprints,
                        source: source
                    )
                    if !conflicts.isEmpty {
                        throw JingyanLibraryError.importConflicts(conflicts)
                    }
                    throw JingyanLibraryError.changedOnDisk(source.root.path)
                }
                throw libraryError(error, path: source.root.path)
            }
        }
    }

    @discardableResult
    public func exportResource(
        _ document: JingyanDocument,
        to destinationDirectory: URL
    ) throws -> URL {
        guard let exported = try exportResources(
            [document],
            to: destinationDirectory
        ).first else {
            throw JingyanLibraryError.fileOperation("export produced no package")
        }
        return exported
    }

    public func exportResources(
        _ documents: [JingyanDocument],
        to destinationDirectory: URL
    ) throws -> [URL] {
        guard !documents.isEmpty else {
            throw JingyanLibraryError.invalidDocument("select at least one resource to export")
        }
        if managedRoot(for: destinationDirectory) != nil { throw RepositoryError.readOnly(destinationDirectory.path) }
        for document in documents {
            try requireExistingSource(for: document)
        }
        let destination = destinationDirectory.standardizedFileURL.resolvingSymlinksInPath()
        guard try pathKind(at: destination) == .directory else {
            throw JingyanLibraryError.invalidSource(
                "export destination must be a real directory: \(destination.path)"
            )
        }
        let packageNames = documents.map(\.packageName)
        guard Set(packageNames).count == packageNames.count else {
            throw JingyanLibraryError.alreadyExists(
                "selected resources contain duplicate package names"
            )
        }
        let targets = documents.map { document in
            destination.appendingPathComponent(document.packageName, isDirectory: true)
        }
        for (document, target) in zip(documents, targets) {
            try rejectOverlap(document.packageURL, target)
        }

        let destinationSource = exportDestinationSource(destination)
        let sources = documents.map(\.source) + (destinationSource.map { [$0] } ?? [])
        let writableRoots = destinationSource.map { Set([$0.root.path]) } ?? []
        return try withLibraryLocks(sources: sources, writableRoots: writableRoots) {
            for (document, target) in zip(documents, targets) {
                try validateCurrent(document)
                guard try pathKind(at: target) == .missing else {
                    throw JingyanLibraryError.alreadyExists(target.path)
                }
            }
            let initialFingerprints = try documents.map { document in
                try packageFingerprint(document.packageURL)
            }
            let stagingRoot = destination.appendingPathComponent(
                ".jingyan-export-\(UUID().uuidString)",
                isDirectory: true
            )
            defer { try? FileManager.default.removeItem(at: stagingRoot) }
            var movedTargets: [URL] = []

            do {
                try FileManager.default.createDirectory(
                    at: stagingRoot,
                    withIntermediateDirectories: false
                )
                for (index, document) in documents.enumerated() {
                    let stagingPackage = stagingRoot.appendingPathComponent(
                        document.packageName,
                        isDirectory: true
                    )
                    try FileManager.default.copyItem(
                        at: document.packageURL,
                        to: stagingPackage
                    )
                    let copiedFingerprint = try packageFingerprint(stagingPackage)
                    guard copiedFingerprint == initialFingerprints[index] else {
                        throw JingyanLibraryError.invalidDocument(
                            "exported package copy does not match its source"
                        )
                    }
                    guard try self.document(
                        in: stagingPackage,
                        source: document.source
                    ) != nil else {
                        throw JingyanLibraryError.invalidDocument(
                            "exported package failed validation: \(document.packageURL.path)"
                        )
                    }
                }

                for (index, document) in documents.enumerated() {
                    let finalFingerprint = try packageFingerprint(document.packageURL)
                    guard finalFingerprint == initialFingerprints[index] else {
                        throw JingyanLibraryError.changedOnDisk(document.packageURL.path)
                    }
                }

                for (document, target) in zip(documents, targets) {
                    guard try pathKind(at: target) == .missing else {
                        throw JingyanLibraryError.alreadyExists(target.path)
                    }
                    let stagingPackage = stagingRoot.appendingPathComponent(
                        document.packageName,
                        isDirectory: true
                    )
                    try FileManager.default.moveItem(at: stagingPackage, to: target)
                    movedTargets.append(target)
                }
                return targets
            } catch {
                let rollbackFailures = rollbackCreatedTargets(movedTargets)
                if !rollbackFailures.isEmpty {
                    throw JingyanLibraryError.fileOperation(
                        "batch export failed and rollback failed: "
                            + rollbackFailures.joined(separator: ", ")
                    )
                }
                throw libraryError(error, path: destination.path)
            }
        }
    }

    @discardableResult
    public func delete(_ document: JingyanDocument) throws -> URL {
        try requireExistingSource(for: document)

        return try withLibraryLock(
            source: document.source,
            createParentDirectories: false,
            writable: true
        ) {
            try validateCurrent(document)
            do {
                return try trashResource(document.packageURL)
            } catch {
                throw libraryError(error, path: document.packageURL.path)
            }
        }
    }

    private func projectSources(globalRoot: URL) throws -> [JingyanSource] {
        let registryURL = globalRoot.appendingPathComponent(".projects.json")
        let registryKind = try pathKind(at: registryURL)
        if registryKind == .missing {
            return []
        }
        guard registryKind == .regularFile else {
            throw JingyanLibraryError.invalidRegistry(
                "registry must be a regular file: \(registryURL.path)"
            )
        }

        let registry: ProjectRegistry
        do {
            registry = try JSONDecoder().decode(
                ProjectRegistry.self,
                from: Data(contentsOf: registryURL)
            )
        } catch {
            throw JingyanLibraryError.invalidRegistry(error.localizedDescription)
        }
        guard registry.version == 1 else {
            throw JingyanLibraryError.invalidRegistry(
                "unsupported version \(registry.version)"
            )
        }

        var seenRoots: Set<String> = []
        var sources: [JingyanSource] = []
        for project in registry.projects {
            let suppliedRoot = URL(fileURLWithPath: project.root, isDirectory: true)
            let suppliedSource = suppliedRoot.appendingPathComponent(project.jingyan)
            if managedRoot(for: suppliedRoot) != nil || managedRoot(for: suppliedSource) != nil { continue }
            let projectRoot = try canonicalProjectRoot(project.root)
            let sourceRoot = try projectSourceRoot(
                relativePath: project.jingyan,
                projectRoot: projectRoot
            )
            guard managedRoot(for: sourceRoot) == nil else { continue }
            guard seenRoots.insert(sourceRoot.path).inserted else { continue }
            let name = project.name.trimmingCharacters(in: .whitespacesAndNewlines)
            sources.append(JingyanSource(
                id: "project:\(sourceRoot.path)",
                kind: .project,
                name: name.isEmpty ? projectRoot.lastPathComponent : name,
                root: sourceRoot,
                available: try pathKind(at: sourceRoot) == .directory
            ))
        }
        return sources.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private func documents(in source: JingyanSource) throws -> [JingyanDocument] {
        let sourceKind = try pathKind(at: source.root)
        if sourceKind == .missing {
            return []
        }
        guard sourceKind == .directory else {
            throw JingyanLibraryError.invalidSource(
                "source must be a real directory: \(source.root.path)"
            )
        }
        let children: [URL]
        do {
            children = try FileManager.default.contentsOfDirectory(
                at: source.root,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
        } catch {
            throw JingyanLibraryError.invalidSource(
                "cannot list \(source.root.path): \(error.localizedDescription)"
            )
        }
        return try children
            .filter { try pathKind(at: $0) == .directory }
            .compactMap { try document(in: $0, source: source) }
            .filter { !internalManagementSkill($0) }
    }

    private func internalManagementSkill(_ document: JingyanDocument) -> Bool {
        document.source.kind == .global
            && document.resourceType == .skill
            && document.packageName == "jingyan"
    }

    func validatedDocuments(in package: URL) throws -> [JingyanDocument] {
        let source = JingyanSource(id: "validation", kind: .global, name: "Validation",
                                  root: package.deletingLastPathComponent(), available: true)
        return try document(in: package, source: source).map { [$0] } ?? []
    }

    private func document(
        in package: URL,
        source: JingyanSource
    ) throws -> JingyanDocument? {
        let jingyanManifest = package.appendingPathComponent("JINGYAN.md")
        let skillManifest = package.appendingPathComponent("SKILL.md")
        let jingyanPresent = try pathKind(at: jingyanManifest) == .regularFile
        let skillPresent = try pathKind(at: skillManifest) == .regularFile
        guard jingyanPresent != skillPresent else { return nil }

        let resourceType: JingyanResourceType = jingyanPresent ? .jingyan : .skill
        let manifest = jingyanPresent ? jingyanManifest : skillManifest
        let data: Data
        do {
            data = try Data(contentsOf: manifest)
        } catch {
            return nil
        }
        guard let contents = String(data: data, encoding: .utf8),
              let metadata = try? metadata(from: contents, resourceType: resourceType) else {
            return nil
        }
        if resourceType == .skill, metadata.title != package.lastPathComponent {
            return nil
        }
        let modifiedAt = try? manifest.resourceValues(forKeys: [.contentModificationDateKey])
            .contentModificationDate
        return JingyanDocument(
            id: "\(source.id):\(package.lastPathComponent)",
            packageName: package.lastPathComponent,
            resourceType: resourceType,
            title: metadata.title,
            kind: metadata.kind,
            failureReason: metadata.failureReason,
            failureReasonConfidence: metadata.failureReasonConfidence,
            source: source,
            packageURL: package,
            manifestURL: manifest,
            markdownBody: try markdownBody(contents),
            fingerprint: fingerprint(data),
            sortDate: metadata.updatedAt ?? metadata.createdAt ?? modifiedAt ?? .distantPast
        )
    }

    private func prepareSource(_ source: JingyanSource) throws {
        let kind = try pathKind(at: source.root)
        let allowedMissing = source.kind == .global && kind == .missing
        guard allowedMissing || kind == .directory else {
            throw JingyanLibraryError.invalidSource(
                "source must be a real directory: \(source.root.path)"
            )
        }
        if kind == .missing {
            do {
                try FileManager.default.createDirectory(
                    at: source.root,
                    withIntermediateDirectories: true
                )
            } catch {
                throw JingyanLibraryError.fileOperation(error.localizedDescription)
            }
        }
    }

    private func validateCurrent(_ document: JingyanDocument) throws {
        try validatePackageName(document.packageName)
        let expectedPackage = document.source.root.appendingPathComponent(document.packageName)
            .standardizedFileURL
        let manifestName = document.resourceType == .jingyan ? "JINGYAN.md" : "SKILL.md"
        guard document.packageURL.standardizedFileURL == expectedPackage,
              document.manifestURL.standardizedFileURL == expectedPackage.appendingPathComponent(manifestName),
              expectedPackage.resolvingSymlinksInPath() == expectedPackage else {
            throw JingyanLibraryError.invalidDocument("resource path escapes its source")
        }
        guard try pathKind(at: document.packageURL) == .directory,
              try pathKind(at: document.manifestURL) == .regularFile else {
            throw JingyanLibraryError.changedOnDisk(document.manifestURL.path)
        }
        let currentData: Data
        do {
            currentData = try Data(contentsOf: document.manifestURL)
        } catch {
            throw JingyanLibraryError.fileOperation(error.localizedDescription)
        }
        guard fingerprint(currentData) == document.fingerprint else {
            throw JingyanLibraryError.changedOnDisk(document.manifestURL.path)
        }
    }

    private func withLibraryLock<T>(
        source: JingyanSource,
        createParentDirectories: Bool = true,
        writable: Bool = false,
        body: () throws -> T
    ) throws -> T {
        try validateManagedSource(source, writable: writable)
        if let root = managedRoot(for: source.root) {
            return try FileLock.withExclusiveLock(at: root.appendingPathComponent(".library.lock"),
                                                  createParentDirectories: false) {
                try validateManagedSource(source, writable: writable)
                return try body()
            }
        }
        let lock = source.root.appendingPathComponent(".jingyan-ui.lock")
        do {
            return try FileLock.withExclusiveLock(
                at: lock,
                createParentDirectories: createParentDirectories,
                body: body
            )
        } catch let error as JingyanLibraryError {
            throw error
        } catch {
            throw JingyanLibraryError.fileOperation(error.localizedDescription)
        }
    }

    private func withLibraryLocks<T>(
        sources: [JingyanSource],
        writableRoots: Set<String> = [],
        body: () throws -> T
    ) throws -> T {
        var roots = Set<String>()
        let uniqueSources = sources
            .filter { source in
                roots.insert(libraryLockKey(source)).inserted
            }
            .sorted { libraryLockKey($0) < libraryLockKey($1) }
        return try withLibraryLocks(
            sources: uniqueSources[...]
        ) {
            // Deduplicate locks, not policy checks: different checkout IDs can share one registry lock.
            for source in sources {
                try validateManagedSource(source, writable: writableRoots.contains(source.root.path))
            }
            return try body()
        }
    }

    private func withLibraryLocks<T>(
        sources: ArraySlice<JingyanSource>,
        body: () throws -> T
    ) throws -> T {
        guard let source = sources.first else { return try body() }
        return try withLibraryLock(
            source: source,
            createParentDirectories: false
        ) {
            try withLibraryLocks(
                sources: sources.dropFirst(),
                body: body
            )
        }
    }

    private func validateManagedSource(_ source: JingyanSource, writable: Bool) throws {
        let supplied = source.root.standardizedFileURL.path
        let resolved = source.root.resolvingSymlinksInPath().standardizedFileURL.path
        guard let root = managedRoot(for: source.root) else {
            guard source.repositoryID == nil else { throw RepositoryError.unsafePath(source.root.path) }
            return
        }
        let checkout = root.appendingPathComponent(".library")
        guard supplied == resolved, try pathKind(at: root) == .directory else {
            throw RepositoryError.unsafePath(source.root.path)
        }
        if resolved == checkout.path, source.repositoryID == "local",
           try pathKind(at: checkout) == .directory,
           try pathKind(at: checkout.appendingPathComponent(".git")) == .directory {
            return
        }
        if !writable, resolved == root.path, source.repositoryID == nil { return }
        throw RepositoryError.readOnly(source.id)
    }

    private func managedRoot(for url: URL) -> URL? {
        for candidate in [url.standardizedFileURL, url.resolvingSymlinksInPath().standardizedFileURL] {
            var current = candidate
            while current.path != "/" && !current.path.isEmpty {
                if current.lastPathComponent.lowercased() == ".jingyan" { return current }
                current = current.deletingLastPathComponent()
            }
        }
        return nil
    }

    private func validatePackageName(_ name: String) throws {
        guard !name.isEmpty, !name.hasPrefix("."), !name.hasPrefix("-"),
              !name.contains("/"), !name.contains("\\"), !name.contains(":"),
              !name.contains(where: { $0.asciiValue.map { $0 < 32 || $0 == 127 } == true }) else {
            throw RepositoryError.unsafePath("invalid package name")
        }
    }

    private func libraryLockKey(_ source: JingyanSource) -> String {
        managedRoot(for: source.root)?.appendingPathComponent(".library.lock").path
            ?? source.root.standardizedFileURL.appendingPathComponent(".jingyan-ui.lock").path
    }

    private func exportDestinationSource(_ directory: URL) -> JingyanSource? {
        guard managedRoot(for: directory) != nil else { return nil }
        return JingyanSource(id: "export-destination", kind: .global, name: "Export destination",
                             root: directory, available: true)
    }

    private func withExportDestinationLock<T>(_ directory: URL, body: () throws -> T) throws -> T {
        guard let source = exportDestinationSource(directory) else { return try body() }
        return try withLibraryLock(source: source, createParentDirectories: false, writable: true, body: body)
    }

    private func rollbackCreatedTargets(_ targets: [URL]) -> [String] {
        var failures: [String] = []
        for target in targets.reversed() {
            do {
                try FileManager.default.removeItem(at: target)
            } catch {
                failures.append("\(target.path): \(error.localizedDescription)")
            }
        }
        return failures
    }

    private func importConflicts(
        targets: [URL],
        incomingFingerprints: [String],
        source: JingyanSource
    ) throws -> [JingyanImportConflict] {
        try zip(targets, incomingFingerprints).compactMap { target, incomingFingerprint in
            let kind = try pathKind(at: target)
            if kind == .missing { return nil }
            guard kind == .directory, try document(in: target, source: source) != nil else {
                throw JingyanLibraryError.alreadyExists(target.path)
            }
            return JingyanImportConflict(
                packageName: target.lastPathComponent,
                targetURL: target.standardizedFileURL.resolvingSymlinksInPath(),
                existingFingerprint: try packageFingerprint(target),
                incomingFingerprint: incomingFingerprint
            )
        }
    }

    private func approvedImportConflicts(
        targets: [URL],
        incomingFingerprints: [String],
        source: JingyanSource,
        approved: [JingyanImportConflict]
    ) throws -> [JingyanImportConflict] {
        let conflicts = try importConflicts(
            targets: targets,
            incomingFingerprints: incomingFingerprints,
            source: source
        )
        guard conflicts.allSatisfy({ approved.contains($0) }) else {
            throw JingyanLibraryError.importConflicts(conflicts)
        }
        return conflicts
    }

    private func rollbackImportedTargets(
        _ targets: [URL],
        expectedFingerprints: [String],
        backups: [(target: URL, backup: URL)]
    ) -> [String] {
        var failures: [String] = []
        for (target, expectedFingerprint) in zip(targets, expectedFingerprints).reversed() {
            do {
                guard try pathKind(at: target) == .directory,
                      try packageFingerprint(target) == expectedFingerprint else {
                    throw JingyanLibraryError.changedOnDisk(target.path)
                }
                try FileManager.default.removeItem(at: target)
            } catch {
                failures.append("\(target.path): \(error.localizedDescription)")
            }
        }
        for (target, backup) in backups.reversed() {
            do {
                guard try pathKind(at: target) == .missing else {
                    throw JingyanLibraryError.alreadyExists(target.path)
                }
                try moveResource(backup, target)
            } catch {
                failures.append("\(target.path): \(error.localizedDescription)")
            }
        }
        return failures
    }

    private func requireExistingSource(for document: JingyanDocument) throws {
        guard try pathKind(at: document.source.root) == .directory else {
            throw JingyanLibraryError.changedOnDisk(document.manifestURL.path)
        }
    }

    private func sourceAvailable(_ root: URL) throws -> Bool {
        let kind = try pathKind(at: root)
        return kind == .directory || kind == .missing
    }

    private func canonicalProjectRoot(_ path: String) throws -> URL {
        guard (path as NSString).isAbsolutePath else {
            throw JingyanLibraryError.invalidRegistry(
                "project root must be absolute: \(path)"
            )
        }
        return URL(fileURLWithPath: path, isDirectory: true)
            .standardizedFileURL
            .resolvingSymlinksInPath()
    }

    private func projectSourceRoot(
        relativePath: String,
        projectRoot: URL
    ) throws -> URL {
        guard !relativePath.isEmpty, !(relativePath as NSString).isAbsolutePath else {
            throw JingyanLibraryError.invalidRegistry(
                "jingyan path must be relative: \(relativePath)"
            )
        }
        let source = projectRoot
            .appendingPathComponent(relativePath, isDirectory: true)
            .standardizedFileURL
            .resolvingSymlinksInPath()
        guard source.path.hasPrefix(projectRoot.path + "/") else {
            throw JingyanLibraryError.invalidRegistry(
                "jingyan path escapes the project: \(relativePath)"
            )
        }
        return source
    }

    private func metadata(
        from contents: String,
        resourceType: JingyanResourceType
    ) throws -> ManifestMetadata {
        let values = try frontmatter(contents)
        switch resourceType {
        case .jingyan:
            _ = try requiredScalar("id", values: values)
            let title = try requiredScalar("title", values: values)
            let kind = try requiredScalar("kind", values: values)
            guard JingyanKind(rawValue: kind) != nil else {
                throw JingyanLibraryError.invalidDocument("unsupported kind: \(kind)")
            }
            var failureReason: String?
            var failureReasonConfidence: FailureReasonConfidence?
            if kind == JingyanKind.failure.rawValue {
                failureReason = try requiredScalar("failure_reason", values: values)
                let rawConfidence = try requiredScalar(
                    "failure_reason_confidence",
                    values: values
                )
                guard let confidence = FailureReasonConfidence(rawValue: rawConfidence) else {
                    throw JingyanLibraryError.invalidDocument(
                        "unsupported failure reason confidence: \(rawConfidence)"
                    )
                }
                failureReasonConfidence = confidence
            }
            return ManifestMetadata(
                title: title,
                kind: kind,
                failureReason: failureReason,
                failureReasonConfidence: failureReasonConfidence,
                createdAt: date(values["created_at"]),
                updatedAt: date(values["updated_at"])
            )
        case .skill:
            let name = try requiredScalar("name", values: values)
            _ = try requiredScalar("description", values: values)
            return ManifestMetadata(
                title: name,
                kind: "skill",
                failureReason: nil,
                failureReasonConfidence: nil,
                createdAt: date(values["created_at"]),
                updatedAt: date(values["updated_at"])
            )
        }
    }

    private func markdownBody(_ contents: String) throws -> String {
        let lines = contents.components(separatedBy: .newlines)
        guard lines.first == "---",
              let closingIndex = lines.dropFirst().firstIndex(of: "---") else {
            throw JingyanLibraryError.invalidDocument(
                "manifest must contain YAML front matter"
            )
        }
        var bodyLines = Array(lines[lines.index(after: closingIndex)...])
        while bodyLines.first?.isEmpty == true {
            bodyLines.removeFirst()
        }
        return bodyLines.joined(separator: "\n")
    }

    private func frontmatter(_ contents: String) throws -> [String: String] {
        let lines = contents.components(separatedBy: .newlines)
        guard lines.first == "---",
              let closingIndex = lines.dropFirst().firstIndex(of: "---") else {
            throw JingyanLibraryError.invalidDocument(
                "manifest must contain YAML front matter"
            )
        }
        var values: [String: String] = [:]
        for line in lines[1..<closingIndex] {
            if line.isEmpty || line.first?.isWhitespace == true || line.hasPrefix("#") {
                continue
            }
            guard let separator = line.firstIndex(of: ":") else {
                throw JingyanLibraryError.invalidDocument(
                    "invalid front matter line: \(line)"
                )
            }
            let key = line[..<separator].trimmingCharacters(in: .whitespaces)
            let rawValue = line[line.index(after: separator)...]
                .trimmingCharacters(in: .whitespaces)
            values[key] = unquoted(rawValue)
        }
        return values
    }

    private func requiredScalar(
        _ key: String,
        values: [String: String]
    ) throws -> String {
        guard let value = values[key],
              !value.isEmpty,
              !value.hasPrefix("["),
              !value.hasPrefix("{") else {
            throw JingyanLibraryError.invalidDocument("missing scalar \(key)")
        }
        return value
    }

    private func unquoted(_ value: String) -> String {
        guard value.count >= 2,
              let first = value.first,
              (first == "\"" || first == "'"),
              value.last == first else {
            return value
        }
        let body = String(value.dropFirst().dropLast())
        guard first == "\"" else { return body }
        return body
            .replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }

    private func fingerprint(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func packageFingerprint(_ package: URL) throws -> String {
        let canonicalPackage = package.standardizedFileURL.resolvingSymlinksInPath()
        var hasher = SHA256()
        try updateFingerprint(
            &hasher,
            directory: canonicalPackage,
            relativeDirectory: ""
        )
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func updateFingerprint(
        _ hasher: inout SHA256,
        directory: URL,
        relativeDirectory: String
    ) throws {
        let children: [URL]
        do {
            children = try FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil
            ).sorted { $0.lastPathComponent < $1.lastPathComponent }
        } catch {
            throw JingyanLibraryError.fileOperation(error.localizedDescription)
        }
        for child in children {
            let name = child.lastPathComponent.precomposedStringWithCompatibilityMapping.lowercased()
            if [".git", ".gitmodules", ".git~1", "git~1"].contains(name) {
                throw JingyanLibraryError.invalidDocument("package contains embedded Git metadata: \(child.path)")
            }
            // Directory enumeration can expand /var to /private/var on macOS.
            // Build relative paths from entry names so aliases cannot change the hash.
            let relativePath = relativeDirectory.isEmpty
                ? child.lastPathComponent
                : "\(relativeDirectory)/\(child.lastPathComponent)"
            switch try pathKind(at: child) {
            case .directory:
                hasher.update(data: Data("directory\0\(relativePath)\0".utf8))
                try updateFingerprint(&hasher, directory: child, relativeDirectory: relativePath)
            case .regularFile:
                hasher.update(data: Data("file\0\(relativePath)\0".utf8))
                do {
                    let contents = try Data(contentsOf: child)
                    // Frame binary payloads so their bytes cannot impersonate another entry.
                    hasher.update(data: Data("\(contents.count)\0".utf8))
                    hasher.update(data: contents)
                } catch {
                    throw JingyanLibraryError.fileOperation(error.localizedDescription)
                }
            case .missing, .symbolicLink, .other:
                throw JingyanLibraryError.invalidDocument(
                    "package contains an unsafe entry: \(child.path)"
                )
            }
        }
    }

    private func rejectOverlap(_ left: URL, _ right: URL) throws {
        let canonicalLeft = left.standardizedFileURL.resolvingSymlinksInPath()
        let canonicalRight = right.standardizedFileURL.resolvingSymlinksInPath()
        let leftPath = canonicalLeft.path
        let rightPath = canonicalRight.path
        guard leftPath != rightPath,
              !leftPath.hasPrefix(rightPath + "/"),
              !rightPath.hasPrefix(leftPath + "/") else {
            throw JingyanLibraryError.invalidSource(
                "resource paths overlap: \(leftPath), \(rightPath)"
            )
        }
    }

    private func date(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        let dayFormatter = DateFormatter()
        dayFormatter.calendar = Calendar(identifier: .gregorian)
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.timeZone = TimeZone(secondsFromGMT: 0)
        dayFormatter.dateFormat = "yyyy-MM-dd"
        if let parsed = dayFormatter.date(from: value) {
            return parsed
        }
        return ISO8601DateFormatter().date(from: value)
    }

    private static func moveToSystemTrash(_ resource: URL) throws -> URL {
        var resultingURL: NSURL?
        try FileManager.default.trashItem(at: resource, resultingItemURL: &resultingURL)
        guard let resultingURL else {
            throw JingyanLibraryError.fileOperation(
                "Trash did not return the destination for \(resource.path)"
            )
        }
        return resultingURL as URL
    }

    private func libraryError(_ error: Error, path: String) -> Error {
        if let repositoryError = error as? RepositoryError { return repositoryError }
        if let libraryError = error as? JingyanLibraryError {
            return libraryError
        }
        return JingyanLibraryError.fileOperation("\(path): \(error.localizedDescription)")
    }
}

private enum ImportTransactionError: Error {
    case conflictsChanged
}

private struct ProjectRegistry: Decodable {
    let version: Int
    let projects: [RegisteredProject]
}

private struct RegisteredProject: Decodable {
    let name: String
    let root: String
    let jingyan: String
}

private struct ManifestMetadata {
    let title: String
    let kind: String
    let failureReason: String?
    let failureReasonConfidence: FailureReasonConfidence?
    let createdAt: Date?
    let updatedAt: Date?
}
