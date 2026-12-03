import AppKit
import JingyanInstallerCore
import Foundation
import SwiftUI

@MainActor
final class JingyanLibraryViewModel: ObservableObject {
    static let allFilterID = "filter:all"
    static let jingyanFilterID = "filter:jingyan"
    static let failuresFilterID = "filter:failure"
    static let skillsFilterID = "filter:skill"

    @Published private(set) var sources: [JingyanSource] = []
    @Published private(set) var documents: [JingyanDocument] = []
    @Published private(set) var selectedFilterID = allFilterID
    @Published private(set) var selectedDocumentID: String?
    @Published private(set) var selectedDocumentIDs: Set<String> = []
    @Published var searchText = "" {
        didSet { normalizeSelectionForVisibleDocuments() }
    }
    @Published private(set) var errorMessage: String?
    @Published private(set) var repositoryError: RepositoryError?
    @Published private(set) var pendingImportReplacement: JingyanImportReplacementRequest?
    @Published private(set) var pendingTrash: JingyanTrashRequest?
    @Published private(set) var loading = false

    let home: URL

    private let service: JingyanLibraryService
    private let snapshotReader: @Sendable () throws -> JingyanLibrarySnapshot
    let repositories: RepositoryViewModel?
    private var issuedImportReplacement: JingyanImportReplacementRequest?
    private var recoveryReadOnly = false
    private var refreshTask: Task<Void, Never>?
    private var refreshRequested = false
    private var selectionAnchorID: String?
    private var documentSelectionExplicitlyCleared = false
    private var issuedTrashRequest: JingyanTrashRequest?

    init(
        service: JingyanLibraryService = JingyanLibraryService(),
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        repositories: RepositoryViewModel? = nil,
        snapshotReader: (@Sendable () throws -> JingyanLibrarySnapshot)? = nil
    ) {
        self.service = service
        self.home = home.standardizedFileURL
        self.repositories = repositories
        self.snapshotReader = snapshotReader ?? { try service.snapshot(home: home) }
    }

    var selectedDocument: JingyanDocument? {
        guard let selectedDocumentID else { return nil }
        return documents.first { $0.id == selectedDocumentID }
    }

    var selectedDocuments: [JingyanDocument] {
        documents.filter { selectedDocumentIDs.contains($0.id) }
    }

    var preferredImportSource: JingyanSource? {
        if let project = importSources.first(where: { $0.id == selectedFilterID && $0.kind == .project }) {
            return project
        }
        return importSources.first { $0.repositoryID == "local" }
    }

    var importSources: [JingyanSource] {
        guard !recoveryReadOnly else { return [] }
        return sources.filter {
            $0.available && canMutate($0)
        }
    }

    func canMutate(_ source: JingyanSource) -> Bool {
        guard source.writable, !recoveryReadOnly else { return false }
        guard source.repositoryID == "local", let repositories else { return true }
        return repositories.snapshot.map { !$0.setupNeeded && $0.gitAvailable } ?? false
    }

    var mutationBlocked: Bool { loading || repositories?.controlsBlocked == true }

    var filteredDocuments: [JingyanDocument] {
        let categoryDocuments = documents.filter { document in
            switch selectedFilterID {
            case Self.allFilterID:
                return true
            case Self.jingyanFilterID:
                return document.resourceType == .jingyan
                    && document.kind != JingyanKind.failure.rawValue
            case Self.failuresFilterID:
                return document.resourceType == .jingyan
                    && document.kind == JingyanKind.failure.rawValue
            case Self.skillsFilterID:
                return document.resourceType == .skill
            default:
                return document.source.id == selectedFilterID
            }
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return categoryDocuments }
        return categoryDocuments.filter { document in
            document.title.localizedCaseInsensitiveContains(query)
                || document.markdownBody.localizedCaseInsensitiveContains(query)
                || document.packageName.localizedCaseInsensitiveContains(query)
                || document.kind.localizedCaseInsensitiveContains(query)
                || document.failureReason?.localizedCaseInsensitiveContains(query) == true
                || document.failureReasonConfidence?.rawValue
                    .localizedCaseInsensitiveContains(query) == true
                || document.source.name.localizedCaseInsensitiveContains(query)
        }
    }

    var allFilteredDocumentsSelected: Bool {
        !filteredDocuments.isEmpty
            && filteredDocuments.allSatisfy { selectedDocumentIDs.contains($0.id) }
    }

    func documentCount(filterID: String) -> Int {
        switch filterID {
        case Self.allFilterID:
            return documents.count
        case Self.jingyanFilterID:
            return documents.lazy.filter {
                $0.resourceType == .jingyan
                    && $0.kind != JingyanKind.failure.rawValue
            }.count
        case Self.failuresFilterID:
            return documents.lazy.filter {
                $0.resourceType == .jingyan
                    && $0.kind == JingyanKind.failure.rawValue
            }.count
        case Self.skillsFilterID:
            return documents.lazy.filter { $0.resourceType == .skill }.count
        default:
            return documents.lazy.filter { $0.source.id == filterID }.count
        }
    }

    func refresh() async {
        if let refreshTask {
            refreshRequested = true
            await refreshTask.value
            return
        }
        guard !loading else { refreshRequested = true; return }
        loading = true
        let task = Task {
            repeat {
                refreshRequested = false
                await refreshOnce()
            } while refreshRequested
            refreshTask = nil
            loading = false
        }
        refreshTask = task
        await task.value
    }

    private func refreshOnce() async {
        do {
            let snapshotReader = snapshotReader
            let snapshot = try await RepositoryViewModel.background { try snapshotReader() }
            let previousDocumentID = selectedDocumentID
            let previousDocumentIDs = selectedDocumentIDs
            sources = snapshot.sources
            documents = snapshot.documents
            if !validFilter(selectedFilterID) {
                selectedFilterID = Self.allFilterID
            }
            restoreSelection(
                documentIDs: previousDocumentIDs,
                primaryDocumentID: previousDocumentID
            )
            errorMessage = nil
            repositoryError = nil
            recoveryReadOnly = false
        } catch {
            present(error)
            if error is RepositoryError { recoveryReadOnly = true }
            if documents.isEmpty, error is RepositoryError {
                recoveryReadOnly = true
                let service = service
                let home = home
                if let fallback = try? await RepositoryViewModel.background({ try service.legacySnapshot(home: home) }) {
                    sources = fallback.sources
                    documents = fallback.documents
                    normalizeSelectionForVisibleDocuments()
                }
            }
        }
    }

    func selectFilter(_ filterID: String) {
        guard validFilter(filterID) else { return }
        selectedFilterID = filterID
        normalizeSelectionForVisibleDocuments()
    }

    func selectDocument(_ document: JingyanDocument, modifiers: NSEvent.ModifierFlags = []) {
        let visibleDocuments = filteredDocuments
        guard let clickedIndex = visibleDocuments.firstIndex(where: { $0.id == document.id }) else {
            return
        }
        documentSelectionExplicitlyCleared = false
        if modifiers.contains(.shift) {
            let anchor = selectionAnchorID ?? selectedDocumentID ?? document.id
            let anchorIndex = visibleDocuments.firstIndex { $0.id == anchor } ?? clickedIndex
            let range = min(anchorIndex, clickedIndex)...max(anchorIndex, clickedIndex)
            let rangeIDs = Set(visibleDocuments[range].map(\.id))
            selectedDocumentIDs = modifiers.contains(.command)
                ? selectedDocumentIDs.union(rangeIDs)
                : rangeIDs
            selectedDocumentID = document.id
            selectionAnchorID = visibleDocuments[anchorIndex].id
        } else if modifiers.contains(.command) {
            toggleDocumentSelection(document)
        } else {
            select(document)
        }
    }

    func selectDocumentForContextMenu(_ document: JingyanDocument) {
        guard !selectedDocumentIDs.contains(document.id) else { return }
        selectDocument(document)
    }

    func selectDocuments(_ documentIDs: Set<String>) {
        updateSelection(documentIDs)
        documentSelectionExplicitlyCleared = selectedDocumentIDs.isEmpty
    }

    private func updateSelection(_ documentIDs: Set<String>) {
        let visibleDocuments = filteredDocuments
        let visibleDocumentIDs = Set(visibleDocuments.map(\.id))
        let validDocumentIDs = documentIDs.intersection(visibleDocumentIDs)
        let addedDocumentIDs = validDocumentIDs.subtracting(selectedDocumentIDs)
        selectedDocumentIDs = validDocumentIDs

        if let addedDocument = visibleDocuments.first(
            where: { addedDocumentIDs.contains($0.id) }
        ) {
            selectedDocumentID = addedDocument.id
        } else if let selectedDocumentID,
                  validDocumentIDs.contains(selectedDocumentID) {
            self.selectedDocumentID = selectedDocumentID
        } else {
            selectedDocumentID = visibleDocuments.first(
                where: { validDocumentIDs.contains($0.id) }
            )?.id
        }
        selectionAnchorID = selectedDocumentID
    }

    func toggleDocumentSelection(_ document: JingyanDocument) {
        guard filteredDocuments.contains(where: { $0.id == document.id }) else { return }
        selectionAnchorID = document.id
        if selectedDocumentIDs.contains(document.id) {
            selectedDocumentIDs.remove(document.id)
            if selectedDocumentID == document.id {
                selectedDocumentID = filteredDocuments.first {
                    selectedDocumentIDs.contains($0.id)
                }?.id
            }
        } else {
            selectedDocumentIDs.insert(document.id)
            selectedDocumentID = document.id
        }
        documentSelectionExplicitlyCleared = selectedDocumentIDs.isEmpty
        if documentSelectionExplicitlyCleared {
            selectionAnchorID = nil
        }
    }

    func selectAllFilteredDocuments() {
        let visibleDocuments = filteredDocuments
        selectedDocumentIDs = Set(visibleDocuments.map(\.id))
        if let selectedDocumentID,
           selectedDocumentIDs.contains(selectedDocumentID) {
            self.selectedDocumentID = selectedDocumentID
        } else {
            selectedDocumentID = visibleDocuments.first?.id
        }
        documentSelectionExplicitlyCleared = selectedDocumentIDs.isEmpty
    }

    func clearDocumentSelection() {
        documentSelectionExplicitlyCleared = true
        selectedDocumentIDs = []
        selectedDocumentID = nil
        selectionAnchorID = nil
    }

    func finishBatchSelection() {
        guard !documentSelectionExplicitlyCleared else { return }
        if let selectedDocumentID,
           selectedDocumentIDs.contains(selectedDocumentID) {
            selectedDocumentIDs = [selectedDocumentID]
            selectionAnchorID = selectedDocumentID
        } else {
            select(filteredDocuments.first)
        }
    }

    @discardableResult
    func importArchive(
        from archive: URL,
        to source: JingyanSource,
        replacing approvedConflicts: [JingyanImportConflict] = []
    ) async -> Bool {
        guard !mutationBlocked else { return false }
        guard repositories?.beginLibraryMutation() != false else { return false }
        loading = true
        defer {
            repositories?.endLibraryMutation()
            finishLoading()
        }
        pendingImportReplacement = nil
        issuedImportReplacement = nil
        let service = service
        let home = home
        do {
            let imported = try await RepositoryViewModel.background {
                try service.importArchive(from: archive, to: source, replacing: approvedConflicts)
            }
            if let repositoryID = source.repositoryID {
                await repositories?.record(sourceID: repositoryID,
                                            packageNames: imported.map(\.packageName), action: .import)
            }
            let snapshot: JingyanLibrarySnapshot
            do {
                snapshot = try await RepositoryViewModel.background { try service.snapshot(home: home) }
            } catch {
                // Files are already saved; refresh failure must never imply that import was rolled back.
                present(error)
                return true
            }
            sources = snapshot.sources
            documents = snapshot.documents
            selectedFilterID = source.id
            let importedIDs = Set(imported.map(\.id))
            selectedDocumentIDs = Set(
                documents.lazy.filter { importedIDs.contains($0.id) }.map(\.id)
            )
            selectedDocumentID = imported.lazy
                .map(\.id)
                .first { selectedDocumentIDs.contains($0) }
            documentSelectionExplicitlyCleared = false
            if selectedDocumentIDs.isEmpty {
                normalizeSelectionForVisibleDocuments()
            }
            selectionAnchorID = selectedDocumentID
            errorMessage = nil
            repositoryError = nil
            return true
        } catch JingyanLibraryError.importConflicts(let conflicts) {
            pendingImportReplacement = JingyanImportReplacementRequest(
                archiveURL: archive,
                source: source,
                conflicts: conflicts
            )
            issuedImportReplacement = pendingImportReplacement
            errorMessage = nil
            return false
        } catch {
            present(error)
            return false
        }
    }

    @discardableResult
    func confirmImportReplacement(_ request: JingyanImportReplacementRequest) async -> Bool {
        guard issuedImportReplacement == request, !mutationBlocked else { return false }
        issuedImportReplacement = nil
        return await importArchive(
            from: request.archiveURL,
            to: request.source,
            replacing: request.conflicts
        )
    }

    func cancelImportReplacement() {
        pendingImportReplacement = nil
        issuedImportReplacement = nil
    }

    func dismissImportReplacement() { pendingImportReplacement = nil }

    @discardableResult
    func exportSelected(to archive: URL) async -> URL? {
        guard !loading else { return nil }
        let resources = selectedDocuments
        guard !resources.isEmpty else { return nil }
        loading = true
        defer { finishLoading() }
        do {
            let service = service
            let exported = try await RepositoryViewModel.background { try service.exportArchive(resources, to: archive) }
            errorMessage = nil
            return exported
        } catch {
            present(error)
            return nil
        }
    }

    func deleteSelected() async {
        requestTrashSelection()
        if let request = pendingTrash { _ = await confirmTrash(request) }
    }

    func requestTrashSelection() {
        guard !mutationBlocked else { return }
        let resources = selectedDocuments
        guard resources.allSatisfy({ canMutate($0.source) }) else {
            present(RepositoryError.readOnly(resources.first?.source.name ?? ""))
            return
        }
        let request = resources.isEmpty ? nil : JingyanTrashRequest(documents: resources)
        issuedTrashRequest = request
        pendingTrash = request
    }

    func cancelTrash() {
        pendingTrash = nil
        issuedTrashRequest = nil
    }

    // Binding dismissal does not revoke the still-captured confirm button action.
    func dismissTrash() { pendingTrash = nil }

    @discardableResult
    func confirmTrash(_ request: JingyanTrashRequest) async -> Bool {
        guard !mutationBlocked, issuedTrashRequest == request, !request.documents.isEmpty else { return false }
        guard repositories?.beginLibraryMutation() != false else { return false }
        loading = true
        defer {
            repositories?.endLibraryMutation()
            finishLoading()
        }
        issuedTrashRequest = nil
        pendingTrash = nil

        var deletedPackages: [String: [String]] = [:]
        for (index, document) in request.documents.enumerated() {
            do {
                let service = service
                _ = try await RepositoryViewModel.background { try service.delete(document) }
                documents.removeAll { $0.id == document.id }
                selectedDocumentIDs.remove(document.id)
                if let repositoryID = document.source.repositoryID {
                    deletedPackages[repositoryID, default: []].append(document.packageName)
                }
            } catch {
                let remainingDocuments = request.documents[index...]
                selectedDocumentIDs = Set(remainingDocuments.map(\.id))
                selectedDocumentID = remainingDocuments.first?.id
                selectionAnchorID = selectedDocumentID
                documentSelectionExplicitlyCleared = false
                present(error)
                await recordDeletions(deletedPackages)
                return false
            }
        }

        normalizeSelectionForVisibleDocuments()
        errorMessage = nil
        repositoryError = nil
        await recordDeletions(deletedPackages)
        return true
    }

    private func recordDeletions(_ packages: [String: [String]]) async {
        for (sourceID, names) in packages.sorted(by: { $0.key < $1.key }) {
            await repositories?.record(sourceID: sourceID, packageNames: names, action: .deletion)
        }
    }

    private func present(_ error: Error) {
        repositoryError = error as? RepositoryError
        errorMessage = repositoryError == nil ? error.localizedDescription : nil
    }

    private func finishLoading() {
        loading = false
        if refreshRequested {
            refreshRequested = false
            Task { await refresh() }
        }
    }

    func localizedError(language: JingyanAppLanguage, bundle: Bundle = .main) -> String? {
        repositoryError.map { RepositoryPresentation.error($0, language: language, bundle: bundle) } ?? errorMessage
    }

    func clearError() {
        errorMessage = nil
        repositoryError = nil
    }

    private func validFilter(_ filterID: String) -> Bool {
        filterID == Self.allFilterID
            || filterID == Self.jingyanFilterID
            || filterID == Self.failuresFilterID
            || filterID == Self.skillsFilterID
            || sources.contains { $0.id == filterID }
    }

    private func select(_ document: JingyanDocument?) {
        updateSelection(document.map { Set([$0.id]) } ?? [])
    }

    private func restoreSelection(
        documentIDs: Set<String>,
        primaryDocumentID: String?
    ) {
        guard !documentSelectionExplicitlyCleared else { return }
        let visibleDocuments = filteredDocuments
        let visibleDocumentIDs = Set(visibleDocuments.map(\.id))
        let restoredDocumentIDs = documentIDs.intersection(visibleDocumentIDs)
        guard !restoredDocumentIDs.isEmpty else {
            select(visibleDocuments.first)
            return
        }
        selectedDocumentIDs = restoredDocumentIDs
        if let primaryDocumentID,
           restoredDocumentIDs.contains(primaryDocumentID) {
            selectedDocumentID = primaryDocumentID
        } else {
            selectedDocumentID = visibleDocuments.first(
                where: { restoredDocumentIDs.contains($0.id) }
            )?.id
        }
        if !visibleDocumentIDs.contains(selectionAnchorID ?? "") {
            selectionAnchorID = selectedDocumentID
        }
    }

    private func normalizeSelectionForVisibleDocuments() {
        guard !documentSelectionExplicitlyCleared else { return }
        guard !documents.isEmpty else {
            select(nil)
            return
        }
        let visibleDocuments = filteredDocuments
        let visibleDocumentIDs = Set(visibleDocuments.map(\.id))
        let retainedDocumentIDs = selectedDocumentIDs.intersection(visibleDocumentIDs)
        if retainedDocumentIDs.isEmpty {
            select(visibleDocuments.first)
        } else {
            let previousAnchorID = selectionAnchorID
            updateSelection(retainedDocumentIDs)
            if let previousAnchorID, visibleDocumentIDs.contains(previousAnchorID) {
                selectionAnchorID = previousAnchorID
            }
        }
    }
}
