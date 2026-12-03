import AppKit
import Foundation
import XCTest
@testable import JingyanInstallerApp
@testable import JingyanInstallerCore

@MainActor
final class JingyanLibraryViewModelTests: XCTestCase {
    func testCommandClickTogglesSelectionAndPlainClickReplacesIt() async throws {
        let fixture = try LibraryFixture()
        let first = try fixture.create(title: "Alpha", kind: .solution)
        let second = try fixture.create(title: "Beta", kind: .solution)
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()

        viewModel.selectDocument(first)
        viewModel.selectDocument(second, modifiers: .command)
        XCTAssertEqual(viewModel.selectedDocumentIDs, [first.id, second.id])
        XCTAssertEqual(viewModel.selectedDocumentID, second.id)

        viewModel.selectDocument(second, modifiers: .command)
        XCTAssertEqual(viewModel.selectedDocumentIDs, [first.id])
        XCTAssertEqual(viewModel.selectedDocumentID, first.id)

        viewModel.selectDocument(second, modifiers: .command)
        viewModel.selectDocument(second)
        XCTAssertEqual(viewModel.selectedDocumentIDs, [second.id])
        viewModel.selectDocument(second, modifiers: .command)
        XCTAssertTrue(viewModel.selectedDocumentIDs.isEmpty)
        XCTAssertNil(viewModel.selectedDocumentID)
    }

    func testShiftClickUsesStableAnchorAndVisibleSortOrder() async throws {
        let fixture = try LibraryFixture()
        for title in ["Alpha", "Beta", "Charlie", "Delta", "Echo"] {
            _ = try fixture.create(title: title, kind: .solution)
        }
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        let documents = viewModel.filteredDocuments

        viewModel.selectDocument(documents[1])
        viewModel.selectDocument(documents[4], modifiers: .shift)
        XCTAssertEqual(viewModel.selectedDocumentIDs, Set(documents[1...4].map(\.id)))
        XCTAssertEqual(viewModel.selectedDocumentID, documents[4].id)
        viewModel.selectDocument(documents[2], modifiers: .shift)
        XCTAssertEqual(viewModel.selectedDocumentIDs, Set(documents[1...2].map(\.id)))
        viewModel.selectDocument(documents[0], modifiers: .shift)
        XCTAssertEqual(viewModel.selectedDocumentIDs, Set(documents[0...1].map(\.id)))

        viewModel.selectDocument(documents[4], modifiers: .command)
        viewModel.selectDocument(documents[3], modifiers: [.command, .shift])
        XCTAssertEqual(
            viewModel.selectedDocumentIDs,
            Set([documents[0].id, documents[1].id, documents[3].id, documents[4].id])
        )
    }

    func testShiftSelectionDropsHiddenAnchorAfterFiltering() async throws {
        let fixture = try LibraryFixture()
        _ = try fixture.create(title: "Alpha", kind: .workflow)
        _ = try fixture.create(title: "Beta match", kind: .solution)
        _ = try fixture.create(title: "Charlie match", kind: .solution)
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        let hidden = try XCTUnwrap(viewModel.filteredDocuments.first)
        viewModel.selectDocument(hidden)

        viewModel.searchText = "match"
        viewModel.selectDocument(try XCTUnwrap(viewModel.filteredDocuments.last), modifiers: .shift)
        XCTAssertEqual(viewModel.selectedDocumentIDs, Set(viewModel.filteredDocuments.map(\.id)))
        XCTAssertFalse(viewModel.selectedDocumentIDs.contains(hidden.id))
        viewModel.selectDocument(hidden, modifiers: .command)
        XCTAssertFalse(viewModel.selectedDocumentIDs.contains(hidden.id))
    }

    func testContextMenuPreservesSelectedGroupButSelectsUnselectedRow() async throws {
        let fixture = try LibraryFixture()
        let first = try fixture.create(title: "Alpha", kind: .solution)
        let second = try fixture.create(title: "Beta", kind: .solution)
        let third = try fixture.create(title: "Charlie", kind: .solution)
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        viewModel.selectDocuments([first.id, second.id])

        viewModel.selectDocumentForContextMenu(second)
        XCTAssertEqual(viewModel.selectedDocumentIDs, [first.id, second.id])
        viewModel.selectDocumentForContextMenu(third)
        XCTAssertEqual(viewModel.selectedDocumentIDs, [third.id])
        XCTAssertEqual(viewModel.selectedDocumentID, third.id)
    }

    func testExplicitlyClearedSelectionStaysEmptyAfterRefresh() async throws {
        let fixture = try LibraryFixture()
        _ = try fixture.create(title: "Alpha", kind: .solution)
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        XCTAssertNotNil(viewModel.selectedDocument)

        viewModel.clearDocumentSelection()
        await viewModel.refresh()

        XCTAssertTrue(viewModel.selectedDocumentIDs.isEmpty)
        XCTAssertNil(viewModel.selectedDocument)
    }

    func testExplicitlyClearedSelectionStaysEmptyThroughSearchAndFilters() async throws {
        let fixture = try LibraryFixture()
        _ = try fixture.create(title: "Alpha", kind: .solution)
        try fixture.createSkill(named: "beta-skill")
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        viewModel.clearDocumentSelection()

        viewModel.searchText = "Alpha"
        XCTAssertNil(viewModel.selectedDocumentID)
        viewModel.searchText = ""
        viewModel.selectFilter(JingyanLibraryViewModel.skillsFilterID)

        XCTAssertEqual(viewModel.filteredDocuments.count, 1)
        XCTAssertTrue(viewModel.selectedDocumentIDs.isEmpty)
        XCTAssertNil(viewModel.selectedDocumentID)
    }

    func testFinishingBatchSelectionDoesNotUndoExplicitClear() async throws {
        let fixture = try LibraryFixture()
        _ = try fixture.create(title: "Alpha", kind: .solution)
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        viewModel.clearDocumentSelection()

        viewModel.finishBatchSelection()

        XCTAssertTrue(viewModel.selectedDocumentIDs.isEmpty)
        XCTAssertNil(viewModel.selectedDocumentID)
    }

    func testShiftClickAfterClearAndRefreshStartsANewRange() async throws {
        let fixture = try LibraryFixture()
        for title in ["Alpha", "Beta", "Charlie"] {
            _ = try fixture.create(title: title, kind: .solution)
        }
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        let documents = viewModel.filteredDocuments
        viewModel.selectDocument(documents[0])
        viewModel.clearDocumentSelection()
        await viewModel.refresh()

        viewModel.selectDocument(documents[2], modifiers: .shift)

        XCTAssertEqual(viewModel.selectedDocumentIDs, [documents[2].id])
        XCTAssertEqual(viewModel.selectedDocumentID, documents[2].id)
    }

    func testNativeEmptySelectionAndCommandDeselectionPersistAcrossRefresh() async throws {
        let fixture = try LibraryFixture()
        let document = try fixture.create(title: "Alpha", kind: .solution)
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        viewModel.selectDocuments([])
        await viewModel.refresh()
        XCTAssertNil(viewModel.selectedDocumentID)

        viewModel.selectDocument(document)
        viewModel.selectDocument(document, modifiers: .command)
        await viewModel.refresh()

        XCTAssertTrue(viewModel.selectedDocumentIDs.isEmpty)
        XCTAssertNil(viewModel.selectedDocumentID)
    }

    func testExplicitSelectionRestoresAutomaticSelectionWhenFilteredOut() async throws {
        let fixture = try LibraryFixture()
        let first = try fixture.create(title: "Alpha", kind: .solution)
        let second = try fixture.create(title: "Beta", kind: .solution)
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        viewModel.clearDocumentSelection()
        viewModel.selectDocument(first)

        viewModel.searchText = "Beta"

        XCTAssertEqual(viewModel.selectedDocumentIDs, [second.id])
    }

    func testNaturallyEmptySearchDoesNotSuppressLaterAutomaticSelection() async throws {
        let fixture = try LibraryFixture()
        let document = try fixture.create(title: "Alpha", kind: .solution)
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        viewModel.searchText = "no matching resource"
        XCTAssertNil(viewModel.selectedDocumentID)

        viewModel.searchText = ""

        XCTAssertEqual(viewModel.selectedDocumentIDs, [document.id])
    }

    func testRefreshSelectsNewestDocumentAndSearchesRenderedBody() async throws {
        let fixture = try LibraryFixture()
        _ = try fixture.create(title: "Alpha workflow", kind: .workflow)
        _ = try fixture.create(title: "Beta solution", kind: .solution)
        let viewModel = JingyanLibraryViewModel(home: fixture.home)

        await viewModel.refresh()
        viewModel.searchText = "Beta"

        XCTAssertEqual(viewModel.documents.count, 2)
        XCTAssertEqual(viewModel.filteredDocuments.map(\.title), ["Beta solution"])
        XCTAssertFalse(viewModel.selectedDocument?.markdownBody.contains("---") == true)
    }

    func testResourceTypeFiltersSeparateJingyansAndSkills() async throws {
        let fixture = try LibraryFixture()
        _ = try fixture.create(title: "Jingyan note", kind: .solution)
        _ = try fixture.create(title: "Failed route", kind: .failure)
        try fixture.createSkill(named: "workflow-skill")
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()

        viewModel.selectFilter(JingyanLibraryViewModel.jingyanFilterID)
        XCTAssertEqual(viewModel.filteredDocuments.map(\.resourceType), [.jingyan])
        XCTAssertEqual(viewModel.filteredDocuments.map(\.title), ["Jingyan note"])
        XCTAssertEqual(
            viewModel.documentCount(
                filterID: JingyanLibraryViewModel.jingyanFilterID
            ),
            1
        )

        viewModel.selectFilter(JingyanLibraryViewModel.failuresFilterID)
        XCTAssertEqual(viewModel.filteredDocuments.map(\.title), ["Failed route"])
        XCTAssertEqual(
            viewModel.documentCount(
                filterID: JingyanLibraryViewModel.failuresFilterID
            ),
            1
        )

        viewModel.selectFilter(JingyanLibraryViewModel.skillsFilterID)
        XCTAssertEqual(viewModel.filteredDocuments.map(\.resourceType), [.skill])
        XCTAssertEqual(viewModel.selectedDocument?.title, "workflow-skill")
    }

    func testSearchIncludesFailureReasonMetadata() async throws {
        let fixture = try LibraryFixture()
        _ = try fixture.create(title: "Failed route", kind: .failure)
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()

        viewModel.searchText = "tested route failed"

        XCTAssertEqual(viewModel.filteredDocuments.map(\.title), ["Failed route"])
    }

    func testUnknownFailurePresentationRequiresUserJudgment() async throws {
        let fixture = try LibraryFixture()
        let document = try fixture.create(
            title: "Uncertain failed route",
            kind: .failure,
            failureReason: "The proxy may have rejected the request.",
            failureReasonConfidence: .unknown
        )

        let notice = try XCTUnwrap(
            JingyanResourcePresentation.failureNotice(for: document)
        )

        XCTAssertEqual(notice.reason, "The proxy may have rejected the request.")
        XCTAssertEqual(notice.confidence, .unknown)
        XCTAssertTrue(notice.requiresUserJudgment)
    }

    func testImportSelectsCopiedResourceInRequestedSource() async throws {
        let fixture = try LibraryFixture()
        let package = try fixture.incomingJingyan(
            title: "Imported in UI",
            kind: .convention
        )
        let archive = fixture.temporary.appendingPathComponent("single-import.zip")
        try ZipArchiveTool.create(
            fromContentsOf: package.deletingLastPathComponent(),
            at: archive
        )
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        let source = try XCTUnwrap(viewModel.preferredImportSource)

        await viewModel.importArchive(from: archive, to: source)

        XCTAssertEqual(viewModel.selectedDocument?.title, "Imported in UI")
        XCTAssertEqual(viewModel.selectedDocument?.kind, "convention")
        XCTAssertEqual(viewModel.documents.count, 1)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testBatchImportSelectsEveryImportedResourceInRequestedSource() async throws {
        let fixture = try LibraryFixture()
        let jingyan = try fixture.incomingJingyan(
            title: "Imported jingyan",
            kind: .convention
        )
        let incomingRoot = jingyan.deletingLastPathComponent()
        let skill = incomingRoot.appendingPathComponent(
            "incoming-skill",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: skill, withIntermediateDirectories: true)
        let skillManifest = """
        ---
        name: incoming-skill
        description: Use when testing batch import.
        ---

        # Incoming skill
        """ + "\n"
        try Data(skillManifest.utf8).write(to: skill.appendingPathComponent("SKILL.md"))
        let archive = fixture.temporary.appendingPathComponent("batch-import.zip")
        try ZipArchiveTool.create(fromContentsOf: incomingRoot, at: archive)
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        let source = try XCTUnwrap(viewModel.preferredImportSource)

        let imported = await viewModel.importArchive(from: archive, to: source)

        XCTAssertTrue(imported)
        XCTAssertEqual(viewModel.selectedFilterID, source.id)
        XCTAssertEqual(Set(viewModel.selectedDocuments.map(\.title)), [
            "Imported jingyan",
            "incoming-skill",
        ])
        XCTAssertEqual(viewModel.selectedDocument?.title, "Imported jingyan")
        XCTAssertNil(viewModel.errorMessage)
    }

    func testDeleteSelectedMovesPackageAndClearsFilteredSelection() async throws {
        let fixture = try LibraryFixture()
        let created = try fixture.create(title: "Alpha delete from UI", kind: .solution)
        _ = try fixture.create(title: "Beta remains", kind: .solution)
        let trashRoot = fixture.temporary.appendingPathComponent("system-trash", isDirectory: true)
        let service = JingyanLibraryService(trashResource: { package in
            try FileManager.default.createDirectory(
                at: trashRoot,
                withIntermediateDirectories: true
            )
            let target = trashRoot.appendingPathComponent(package.lastPathComponent)
            try FileManager.default.moveItem(at: package, to: target)
            return target
        })
        let viewModel = JingyanLibraryViewModel(service: service, home: fixture.home)
        await viewModel.refresh()
        viewModel.searchText = "Alpha"

        await viewModel.deleteSelected()

        XCTAssertEqual(viewModel.documents.map(\.title), ["Beta remains"])
        XCTAssertNil(viewModel.selectedDocument)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertFalse(FileManager.default.fileExists(atPath: created.packageURL.path))
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: trashRoot.appendingPathComponent(created.packageName).path
            )
        )
    }

    func testRequestingAndCancelingTrashLeavesPackagesAndSelectionUnchanged() async throws {
        let fixture = try LibraryFixture()
        let document = try fixture.create(title: "Alpha", kind: .solution)
        let viewModel = JingyanLibraryViewModel(service: fixture.trashService(), home: fixture.home)
        await viewModel.refresh()

        viewModel.requestTrashSelection()
        let request = try XCTUnwrap(viewModel.pendingTrash)
        XCTAssertEqual(request.documents, viewModel.selectedDocuments)
        XCTAssertTrue(FileManager.default.fileExists(atPath: document.packageURL.path))

        viewModel.cancelTrash()

        XCTAssertNil(viewModel.pendingTrash)
        XCTAssertEqual(viewModel.selectedDocumentIDs, [document.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: document.packageURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.trashRoot.path))
    }

    func testTrashRequestWithNoSelectionDoesNotTargetAnyResource() async throws {
        let fixture = try LibraryFixture()
        _ = try fixture.create(title: "Alpha", kind: .solution)
        let viewModel = JingyanLibraryViewModel(service: fixture.trashService(), home: fixture.home)
        await viewModel.refresh()
        viewModel.clearDocumentSelection()

        viewModel.requestTrashSelection()

        XCTAssertNil(viewModel.pendingTrash)
        XCTAssertEqual(viewModel.documents.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.trashRoot.path))
    }

    func testConfirmTrashUsesCapturedResourcesAfterSelectionAndPresentationChange() async throws {
        let fixture = try LibraryFixture()
        let first = try fixture.create(title: "Alpha", kind: .solution)
        let second = try fixture.create(title: "Beta", kind: .solution)
        let viewModel = JingyanLibraryViewModel(service: fixture.trashService(), home: fixture.home)
        await viewModel.refresh()
        viewModel.selectDocument(first)
        viewModel.requestTrashSelection()
        let request = try XCTUnwrap(viewModel.pendingTrash)
        viewModel.selectDocument(second)
        viewModel.dismissTrash()

        assertTrue(await viewModel.confirmTrash(request))

        XCTAssertEqual(viewModel.documents.map(\.id), [second.id])
        XCTAssertEqual(viewModel.selectedDocumentIDs, [second.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.packageURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.packageURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.trashedPackage(first).path))
        XCTAssertNil(viewModel.errorMessage)
    }

    func testConfirmTrashMovesMixedJingyanAndSkillSelection() async throws {
        let fixture = try LibraryFixture()
        _ = try fixture.create(title: "Alpha", kind: .solution)
        try fixture.createSkill(named: "beta-skill")
        let viewModel = JingyanLibraryViewModel(service: fixture.trashService(), home: fixture.home)
        await viewModel.refresh()
        viewModel.selectAllFilteredDocuments()
        viewModel.requestTrashSelection()
        let request = try XCTUnwrap(viewModel.pendingTrash)
        XCTAssertEqual(Set(request.documents.map(\.resourceType)), [.jingyan, .skill])

        assertTrue(await viewModel.confirmTrash(request))

        XCTAssertTrue(viewModel.documents.isEmpty)
        XCTAssertTrue(viewModel.selectedDocumentIDs.isEmpty)
        XCTAssertNil(viewModel.selectedDocumentID)
        XCTAssertNil(viewModel.pendingTrash)
        XCTAssertNil(viewModel.errorMessage)
        for document in request.documents {
            XCTAssertFalse(FileManager.default.fileExists(atPath: document.packageURL.path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.trashedPackage(document).path))
        }
    }

    func testPartialTrashFailureRemovesCompletedRowsAndRetainsRemainingSelection() async throws {
        let fixture = try LibraryFixture()
        let first = try fixture.create(title: "Alpha", kind: .solution)
        let second = try fixture.create(title: "Beta", kind: .solution)
        let third = try fixture.create(title: "Charlie", kind: .solution)
        let service = fixture.trashService(failingPackageName: second.packageName)
        let viewModel = JingyanLibraryViewModel(service: service, home: fixture.home)
        await viewModel.refresh()
        viewModel.selectAllFilteredDocuments()
        viewModel.requestTrashSelection()
        let request = try XCTUnwrap(viewModel.pendingTrash)
        XCTAssertEqual(request.documents.map(\.id), [first.id, second.id, third.id])

        assertFalse(await viewModel.confirmTrash(request))

        XCTAssertEqual(viewModel.documents.map(\.id), [second.id, third.id])
        XCTAssertEqual(viewModel.selectedDocumentIDs, [second.id, third.id])
        XCTAssertEqual(viewModel.selectedDocumentID, second.id)
        XCTAssertTrue(viewModel.errorMessage?.contains("Injected trash failure") == true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.packageURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.trashedPackage(first).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.packageURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: third.packageURL.path))
        XCTAssertNil(viewModel.pendingTrash)
    }

    func testConfirmedTrashRequestCannotDeleteSameResourceAgainAfterRestoration() async throws {
        let fixture = try LibraryFixture()
        let document = try fixture.create(title: "Alpha", kind: .solution)
        let viewModel = JingyanLibraryViewModel(service: fixture.trashService(), home: fixture.home)
        await viewModel.refresh()
        viewModel.requestTrashSelection()
        let request = try XCTUnwrap(viewModel.pendingTrash)
        assertTrue(await viewModel.confirmTrash(request))
        try FileManager.default.moveItem(at: fixture.trashedPackage(document), to: document.packageURL)
        await viewModel.refresh()

        assertFalse(await viewModel.confirmTrash(request))

        XCTAssertTrue(FileManager.default.fileExists(atPath: document.packageURL.path))
        XCTAssertEqual(viewModel.documents.map(\.id), [document.id])
    }

    func testNewTrashRequestInvalidatesPreviousRequest() async throws {
        let fixture = try LibraryFixture()
        let first = try fixture.create(title: "Alpha", kind: .solution)
        let second = try fixture.create(title: "Beta", kind: .solution)
        let viewModel = JingyanLibraryViewModel(service: fixture.trashService(), home: fixture.home)
        await viewModel.refresh()
        viewModel.selectDocument(first)
        viewModel.requestTrashSelection()
        let firstRequest = try XCTUnwrap(viewModel.pendingTrash)
        viewModel.selectDocument(second)
        viewModel.requestTrashSelection()
        let secondRequest = try XCTUnwrap(viewModel.pendingTrash)

        assertFalse(await viewModel.confirmTrash(firstRequest))
        XCTAssertEqual(viewModel.pendingTrash, secondRequest)
        assertTrue(await viewModel.confirmTrash(secondRequest))

        XCTAssertTrue(FileManager.default.fileExists(atPath: first.packageURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: second.packageURL.path))
    }

    func testChangedCapturedManifestFailsValidationWithoutTrashingIt() async throws {
        let fixture = try LibraryFixture()
        let document = try fixture.create(title: "Alpha", kind: .solution)
        let viewModel = JingyanLibraryViewModel(service: fixture.trashService(), home: fixture.home)
        await viewModel.refresh()
        viewModel.requestTrashSelection()
        let request = try XCTUnwrap(viewModel.pendingTrash)
        var contents = try Data(contentsOf: document.manifestURL)
        contents.append(Data("\nChanged after confirmation opened.\n".utf8))
        try contents.write(to: document.manifestURL)

        assertFalse(await viewModel.confirmTrash(request))

        XCTAssertNotNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.selectedDocumentIDs, [document.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: document.packageURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.trashRoot.path))
    }

    func testExportSelectedCopiesCompleteResourceAndKeepsSelection() async throws {
        let fixture = try LibraryFixture()
        let created = try fixture.create(title: "Export from UI", kind: .template)
        try Data("attachment".utf8).write(
            to: created.packageURL.appendingPathComponent("example.txt")
        )
        let archive = fixture.temporary.appendingPathComponent("export-from-ui.zip")
        let extracted = fixture.temporary.appendingPathComponent(
            "single-export-extracted",
            isDirectory: true
        )
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()

        let exported = await viewModel.exportSelected(to: archive)
        try FileManager.default.createDirectory(at: extracted, withIntermediateDirectories: true)
        try ZipArchiveTool.extract(try XCTUnwrap(exported), to: extracted)

        XCTAssertEqual(exported, archive)
        XCTAssertEqual(viewModel.selectedDocument?.id, created.id)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: extracted
                    .appendingPathComponent(created.packageName)
                    .appendingPathComponent("example.txt")
                    .path
            )
        )
    }

    func testBatchSelectionExportsEverySelectedResource() async throws {
        let fixture = try LibraryFixture()
        let jingyan = try fixture.create(title: "Selected jingyan", kind: .workflow)
        try fixture.createSkill(named: "selected-skill")
        let archive = fixture.temporary.appendingPathComponent("batch-export.zip")
        let extracted = fixture.temporary.appendingPathComponent(
            "batch-export-extracted",
            isDirectory: true
        )
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        let skill = try XCTUnwrap(viewModel.documents.first { $0.resourceType == .skill })

        viewModel.selectDocuments([jingyan.id, skill.id])
        let exported = await viewModel.exportSelected(to: archive)
        try FileManager.default.createDirectory(at: extracted, withIntermediateDirectories: true)
        try ZipArchiveTool.extract(try XCTUnwrap(exported), to: extracted)

        XCTAssertEqual(viewModel.selectedDocumentIDs, [jingyan.id, skill.id])
        XCTAssertEqual(exported, archive)
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: extracted
                    .appendingPathComponent(jingyan.packageName + "/JINGYAN.md")
                    .path
            )
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: extracted
                    .appendingPathComponent(skill.packageName + "/SKILL.md")
                    .path
            )
        )
        XCTAssertNil(viewModel.errorMessage)
    }

    func testExplicitBatchSelectionCanToggleSelectAllClearAndFinish() async throws {
        let fixture = try LibraryFixture()
        let first = try fixture.create(title: "First resource", kind: .workflow)
        let second = try fixture.create(title: "Second resource", kind: .solution)
        _ = try fixture.create(title: "Third resource", kind: .template)
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()

        viewModel.selectDocument(first)
        viewModel.toggleDocumentSelection(second)

        XCTAssertEqual(viewModel.selectedDocumentID, second.id)
        XCTAssertEqual(viewModel.selectedDocumentIDs, [first.id, second.id])

        viewModel.selectAllFilteredDocuments()
        XCTAssertTrue(viewModel.allFilteredDocumentsSelected)
        XCTAssertEqual(viewModel.selectedDocumentIDs.count, 3)

        viewModel.clearDocumentSelection()
        XCTAssertTrue(viewModel.selectedDocumentIDs.isEmpty)
        XCTAssertNil(viewModel.selectedDocumentID)

        viewModel.toggleDocumentSelection(second)
        viewModel.toggleDocumentSelection(first)
        viewModel.finishBatchSelection()

        XCTAssertEqual(viewModel.selectedDocumentIDs, [first.id])
        XCTAssertEqual(viewModel.selectedDocumentID, first.id)
    }
}

private final class LibraryFixture {
    let temporary: URL
    let home: URL
    private let service = JingyanLibraryService()

    init() throws {
        temporary = FileManager.default.temporaryDirectory.appendingPathComponent(
            "jingyan-ui-tests-\(UUID().uuidString)",
            isDirectory: true
        )
        home = temporary.appendingPathComponent("home", isDirectory: true)
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".jingyan/.library/.git"),
                                                withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: temporary)
    }

    var trashRoot: URL {
        temporary.appendingPathComponent("system-trash", isDirectory: true)
    }

    func trashedPackage(_ document: JingyanDocument) -> URL {
        trashRoot.appendingPathComponent(document.packageName, isDirectory: true)
    }

    func trashService(failingPackageName: String? = nil) -> JingyanLibraryService {
        let trashRoot = trashRoot
        return JingyanLibraryService(trashResource: { package in
            if package.lastPathComponent == failingPackageName {
                throw JingyanLibraryError.fileOperation("Injected trash failure")
            }
            try FileManager.default.createDirectory(at: trashRoot, withIntermediateDirectories: true)
            let target = trashRoot.appendingPathComponent(package.lastPathComponent, isDirectory: true)
            try FileManager.default.moveItem(at: package, to: target)
            return target
        })
    }

    func create(
        title: String,
        kind: JingyanKind,
        failureReason: String = "The tested route failed.",
        failureReasonConfidence: FailureReasonConfidence = .confirmed
    ) throws -> JingyanDocument {
        let packageName = title.lowercased().replacingOccurrences(of: " ", with: "-")
        let root = home.appendingPathComponent(".jingyan/.library", isDirectory: true)
        let package = root.appendingPathComponent(packageName, isDirectory: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        let failureMetadata = kind == .failure
            ? "failure_reason: \(failureReason)\n"
                + "failure_reason_confidence: \(failureReasonConfidence.rawValue)"
            : ""
        let contents = """
        ---
        id: \(UUID().uuidString.lowercased())
        title: \(title)
        created_at: 2026-08-12
        updated_at: 2026-08-12
        kind: \(kind.rawValue)
        \(failureMetadata)
        ---

        # \(title)
        """ + "\n"
        try Data(contents.utf8).write(to: package.appendingPathComponent("JINGYAN.md"))
        return try XCTUnwrap(
            service.snapshot(home: home).documents.first { $0.packageName == packageName }
        )
    }

    func createSkill(named name: String) throws {
        let root = home.appendingPathComponent(".jingyan/.library", isDirectory: true)
        let package = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        let contents = """
        ---
        name: \(name)
        description: Use when testing resource filters.
        ---

        # \(name)
        """ + "\n"
        try Data(contents.utf8).write(to: package.appendingPathComponent("SKILL.md"))
    }

    func incomingJingyan(
        title: String,
        kind: JingyanKind
    ) throws -> URL {
        let root = temporary.appendingPathComponent(
            "incoming-\(UUID().uuidString)",
            isDirectory: true
        )
        let package = root.appendingPathComponent("incoming-resource", isDirectory: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        let failureMetadata = kind == .failure
            ? "failure_reason: The tested route failed.\nfailure_reason_confidence: confirmed"
            : ""
        let contents = """
        ---
        id: \(UUID().uuidString.lowercased())
        title: \(title)
        created_at: 2026-08-12
        updated_at: 2026-08-12
        kind: \(kind.rawValue)
        \(failureMetadata)
        ---

        # \(title)

        Imported content.
        """ + "\n"
        try Data(contents.utf8).write(to: package.appendingPathComponent("JINGYAN.md"))
        return package
    }
}
