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
    @Published private(set) var pendingImportReplacement: JingyanImportReplacementRequest?
    @Published private(set) var pendingTrash: JingyanTrashRequest?
    @Published private(set) var loading = false

    let home: URL

    private let service: JingyanLibraryService
    private var selectionAnchorID: String?
    private var documentSelectionExplicitlyCleared = false
    private var issuedTrashRequest: JingyanTrashRequest?

    init(
        service: JingyanLibraryService = JingyanLibraryService(),
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) {
        self.service = service
        self.home = home.standardizedFileURL
    }

    var selectedDocument: JingyanDocument? {
        guard let selectedDocumentID else { return nil }
        return documents.first { $0.id == selectedDocumentID }
    }

    var selectedDocuments: [JingyanDocument] {
        documents.filter { selectedDocumentIDs.contains($0.id) }
    }

    var preferredImportSource: JingyanSource? {
        sources.first { $0.id == selectedFilterID && $0.available }
            ?? sources.first { $0.kind == .global && $0.available }
            ?? sources.first { $0.available }
    }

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

    func refresh() {
        loading = true
        defer { loading = false }
        do {
            let snapshot = try service.snapshot(home: home)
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
        } catch {
            errorMessage = error.localizedDescription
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
    ) -> Bool {
        pendingImportReplacement = nil
        do {
            let imported = try service.importArchive(
                from: archive,
                to: source,
                replacing: approvedConflicts
            )
            let snapshot = try service.snapshot(home: home)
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
            return true
        } catch JingyanLibraryError.importConflicts(let conflicts) {
            pendingImportReplacement = JingyanImportReplacementRequest(
                archiveURL: archive,
                source: source,
                conflicts: conflicts
            )
            errorMessage = nil
            return false
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func confirmImportReplacement(_ request: JingyanImportReplacementRequest) -> Bool {
        importArchive(
            from: request.archiveURL,
            to: request.source,
            replacing: request.conflicts
        )
    }

    func cancelImportReplacement() {
        pendingImportReplacement = nil
    }

    @discardableResult
    func exportSelected(to archive: URL) -> URL? {
        let resources = selectedDocuments
        guard !resources.isEmpty else { return nil }
        do {
            let exported = try service.exportArchive(resources, to: archive)
            errorMessage = nil
            return exported
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func deleteSelected() {
        guard let selectedDocument else { return }
        do {
            _ = try service.delete(selectedDocument)
            documents.removeAll { $0.id == selectedDocument.id }
            selectedDocumentIDs.remove(selectedDocument.id)
            normalizeSelectionForVisibleDocuments()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func requestTrashSelection() {
        let resources = selectedDocuments
        let request = resources.isEmpty ? nil : JingyanTrashRequest(documents: resources)
        issuedTrashRequest = request
        pendingTrash = request
    }

    func cancelTrash() {
        // SwiftUI may dismiss the alert binding before invoking its captured confirm action.
        pendingTrash = nil
    }

    @discardableResult
    func confirmTrash(_ request: JingyanTrashRequest) -> Bool {
        guard issuedTrashRequest == request, !request.documents.isEmpty else { return false }
        issuedTrashRequest = nil
        pendingTrash = nil

        for (index, document) in request.documents.enumerated() {
            do {
                _ = try service.delete(document)
                documents.removeAll { $0.id == document.id }
                selectedDocumentIDs.remove(document.id)
            } catch {
                let remainingDocuments = request.documents[index...]
                selectedDocumentIDs = Set(remainingDocuments.map(\.id))
                selectedDocumentID = remainingDocuments.first?.id
                selectionAnchorID = selectedDocumentID
                documentSelectionExplicitlyCleared = false
                errorMessage = error.localizedDescription
                return false
            }
        }

        normalizeSelectionForVisibleDocuments()
        errorMessage = nil
        return true
    }

    func clearError() {
        errorMessage = nil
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
