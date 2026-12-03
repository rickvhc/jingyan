import Foundation
import XCTest
@testable import JingyanInstallerCore

final class JingyanImportOverwriteTests: XCTestCase {
    func testImportReportsEveryConflictBeforeWritingAnyPackage() throws {
        let temporary = try TemporaryDirectory()
        let service = JingyanLibraryService()
        _ = try personalCheckout(in: temporary.url)
        let source = try XCTUnwrap(service.snapshot(home: temporary.url).sources.first(where: \.writable))
        let incoming = temporary.url.appendingPathComponent("incoming")
        let packages = try ["first", "second", "new"].map { name in
            try makePackage(name: name, root: incoming, body: "incoming")
        }
        for name in ["first", "second"] {
            _ = try makePackage(name: name, root: source.root, body: "original")
        }

        XCTAssertThrowsError(try service.importResources(from: packages, to: source)) { error in
            guard case JingyanLibraryError.importConflicts(let conflicts) = error else {
                return XCTFail("Expected importConflicts, got \(error)")
            }
            XCTAssertEqual(conflicts.map(\.packageName), ["first", "second"])
            XCTAssertTrue(conflicts.allSatisfy {
                $0.existingFingerprint != $0.incomingFingerprint
                    && $0.targetURL == $0.targetURL.standardizedFileURL.resolvingSymlinksInPath()
            })
        }

        XCTAssertFalse(source.root.appendingPathComponent("new").exists)
        for name in ["first", "second"] {
            XCTAssertEqual(try attachment(in: source.root.appendingPathComponent(name)), "original")
        }
    }

    func testConfirmedSingleImportReplacesWholePackageForBothResourceTypes() throws {
        for resourceType in [JingyanResourceType.jingyan, .skill] {
            let temporary = try TemporaryDirectory()
            let service = JingyanLibraryService()
            _ = try personalCheckout(in: temporary.url)
            let source = try XCTUnwrap(service.snapshot(home: temporary.url).sources.first(where: \.writable))
            let incoming = try makePackage(
                name: "resource", root: temporary.url.appendingPathComponent("incoming"),
                body: "incoming", resourceType: resourceType
            )
            let original = try makePackage(
                name: "resource", root: source.root, body: "original", resourceType: resourceType
            )
            try Data("stale".utf8).write(to: original.appendingPathComponent("stale.txt"))
            let approval = try conflicts { try service.importResource(from: incoming, to: source) }

            let imported = try service.importResource(from: incoming, to: source, replacing: approval)

            XCTAssertEqual(imported.resourceType, resourceType)
            XCTAssertTrue(imported.markdownBody.contains("incoming"))
            XCTAssertEqual(try attachment(in: original), "incoming")
            XCTAssertFalse(original.appendingPathComponent("stale.txt").exists)
            XCTAssertEqual(try attachment(in: incoming), "incoming")
            try assertNoTransactionFolders(in: source.root)
        }
    }

    func testConfirmedArchiveReplacesMixedBatchAndPublishesNewPackage() throws {
        let temporary = try TemporaryDirectory()
        let service = JingyanLibraryService()
        _ = try personalCheckout(in: temporary.url)
        let source = try XCTUnwrap(service.snapshot(home: temporary.url).sources.first(where: \.writable))
        let incomingRoot = temporary.url.appendingPathComponent("incoming")
        for (name, type) in [("jingyan", JingyanResourceType.jingyan), ("skill", .skill)] {
            _ = try makePackage(name: name, root: incomingRoot, body: "incoming", resourceType: type)
            let original = try makePackage(
                name: name, root: source.root, body: "original", resourceType: type
            )
            try Data("stale".utf8).write(to: original.appendingPathComponent("stale.txt"))
        }
        _ = try makePackage(name: "new", root: incomingRoot, body: "incoming")
        let archive = temporary.url.appendingPathComponent("resources.zip")
        try ZipArchiveTool.create(fromContentsOf: incomingRoot, at: archive)
        let approval = try conflicts { try service.importArchive(from: archive, to: source) }

        let imported = try service.importArchive(from: archive, to: source, replacing: approval)

        XCTAssertEqual(Set(imported.map(\.packageName)), ["jingyan", "skill", "new"])
        for document in imported {
            XCTAssertEqual(try attachment(in: document.packageURL), "incoming")
            XCTAssertFalse(document.packageURL.appendingPathComponent("stale.txt").exists)
        }
        try assertNoTransactionFolders(in: source.root)
    }

    func testNewConflictAfterConfirmationReportsFullConflictListWithoutMutation() throws {
        let temporary = try TemporaryDirectory()
        let service = JingyanLibraryService()
        _ = try personalCheckout(in: temporary.url)
        let source = try XCTUnwrap(service.snapshot(home: temporary.url).sources.first(where: \.writable))
        let incomingRoot = temporary.url.appendingPathComponent("incoming")
        let packages = try ["first", "second"].map {
            try makePackage(name: $0, root: incomingRoot, body: "incoming")
        }
        _ = try makePackage(name: "first", root: source.root, body: "original")
        let approval = try conflicts { try service.importResources(from: packages, to: source) }
        _ = try makePackage(name: "second", root: source.root, body: "new conflict")

        let refreshed = try conflicts {
            try service.importResources(from: packages, to: source, replacing: approval)
        }

        XCTAssertEqual(refreshed.map(\.packageName), ["first", "second"])
        XCTAssertEqual(try attachment(in: source.root.appendingPathComponent("first")), "original")
        XCTAssertEqual(try attachment(in: source.root.appendingPathComponent("second")), "new conflict")
    }

    func testChangedExistingAttachmentInvalidatesApproval() throws {
        let temporary = try TemporaryDirectory()
        let service = JingyanLibraryService()
        _ = try personalCheckout(in: temporary.url)
        let source = try XCTUnwrap(service.snapshot(home: temporary.url).sources.first(where: \.writable))
        let incoming = try makePackage(
            name: "resource", root: temporary.url.appendingPathComponent("incoming"), body: "incoming"
        )
        let original = try makePackage(name: "resource", root: source.root, body: "original")
        let approval = try conflicts { try service.importResource(from: incoming, to: source) }
        try Data("changed".utf8).write(to: original.appendingPathComponent("attachment.txt"))

        let refreshed = try conflicts {
            try service.importResource(from: incoming, to: source, replacing: approval)
        }

        XCTAssertNotEqual(refreshed.first?.existingFingerprint, approval.first?.existingFingerprint)
        XCTAssertEqual(try attachment(in: original), "changed")
    }

    func testChangedIncomingAttachmentInvalidatesApproval() throws {
        let temporary = try TemporaryDirectory()
        let service = JingyanLibraryService()
        _ = try personalCheckout(in: temporary.url)
        let source = try XCTUnwrap(service.snapshot(home: temporary.url).sources.first(where: \.writable))
        let incoming = try makePackage(
            name: "resource", root: temporary.url.appendingPathComponent("incoming"), body: "incoming"
        )
        let original = try makePackage(name: "resource", root: source.root, body: "original")
        let approval = try conflicts { try service.importResource(from: incoming, to: source) }
        try Data("changed".utf8).write(to: incoming.appendingPathComponent("attachment.txt"))

        let refreshed = try conflicts {
            try service.importResource(from: incoming, to: source, replacing: approval)
        }

        XCTAssertNotEqual(refreshed.first?.incomingFingerprint, approval.first?.incomingFingerprint)
        XCTAssertEqual(try attachment(in: original), "original")
    }

    func testIncomingFileBoundaryChangeInvalidatesApproval() throws {
        let temporary = try TemporaryDirectory()
        let service = JingyanLibraryService()
        _ = try personalCheckout(in: temporary.url)
        let source = try XCTUnwrap(service.snapshot(home: temporary.url).sources.first(where: \.writable))
        let incoming = try makePackage(
            name: "resource", root: temporary.url.appendingPathComponent("incoming"), body: "incoming"
        )
        let original = try makePackage(name: "resource", root: source.root, body: "original")
        let incomingAttachment = incoming.appendingPathComponent("attachment.txt")
        // Without content-length framing, these bytes can impersonate the next file entry.
        try Data("incomingfile\0extra.txt\0extra".utf8).write(to: incomingAttachment)
        let approval = try conflicts { try service.importResource(from: incoming, to: source) }
        try Data("incoming".utf8).write(to: incomingAttachment)
        try Data("extra".utf8).write(to: incoming.appendingPathComponent("extra.txt"))

        let refreshed = try conflicts {
            try service.importResource(from: incoming, to: source, replacing: approval)
        }

        XCTAssertNotEqual(refreshed.first?.incomingFingerprint, approval.first?.incomingFingerprint)
        XCTAssertEqual(try attachment(in: original), "original")
        XCTAssertFalse(original.appendingPathComponent("extra.txt").exists)
    }

    func testApprovalCannotBeReusedForAnotherLibrary() throws {
        let temporary = try TemporaryDirectory()
        let service = JingyanLibraryService()
        let otherHome = temporary.url.appendingPathComponent("other-home")
        _ = try personalCheckout(in: temporary.url)
        _ = try personalCheckout(in: otherHome)
        let firstSource = try XCTUnwrap(service.snapshot(home: temporary.url).sources.first(where: \.writable))
        let secondSource = try XCTUnwrap(
            service.snapshot(home: otherHome).sources.first(where: \.writable)
        )
        let incoming = try makePackage(
            name: "resource", root: temporary.url.appendingPathComponent("incoming"), body: "incoming"
        )
        _ = try makePackage(name: "resource", root: firstSource.root, body: "original")
        let original = try makePackage(name: "resource", root: secondSource.root, body: "original")
        let approval = try conflicts { try service.importResource(from: incoming, to: firstSource) }

        let refreshed = try conflicts {
            try service.importResource(from: incoming, to: secondSource, replacing: approval)
        }

        XCTAssertNotEqual(refreshed.first?.targetURL, approval.first?.targetURL)
        XCTAssertEqual(try attachment(in: original), "original")
    }

    func testInvalidDirectoryFileAndSymlinkTargetsCannotBeApproved() throws {
        for targetKind in ["directory", "file", "symlink"] {
            let temporary = try TemporaryDirectory()
            let service = JingyanLibraryService()
            _ = try personalCheckout(in: temporary.url)
            let source = try XCTUnwrap(service.snapshot(home: temporary.url).sources.first(where: \.writable))
            let incoming = try makePackage(
                name: "resource", root: temporary.url.appendingPathComponent("incoming"), body: "incoming"
            )
            let original = try makePackage(name: "resource", root: source.root, body: "original")
            let approval = try conflicts { try service.importResource(from: incoming, to: source) }
            try FileManager.default.removeItem(at: original)
            switch targetKind {
            case "directory":
                try FileManager.default.createDirectory(at: original, withIntermediateDirectories: false)
                try Data("keep".utf8).write(to: original.appendingPathComponent("unrelated.txt"))
            case "file":
                try Data("keep".utf8).write(to: original)
            default:
                try FileManager.default.createSymbolicLink(at: original, withDestinationURL: incoming)
            }

            XCTAssertThrowsError(
                try service.importResource(from: incoming, to: source, replacing: approval)
            ) { error in
                guard case JingyanLibraryError.alreadyExists = error else {
                    return XCTFail("Expected alreadyExists, got \(error)")
                }
            }

            XCTAssertTrue(original.exists)
            XCTAssertEqual(try attachment(in: incoming), "incoming")
            if targetKind == "directory" {
                XCTAssertTrue(original.appendingPathComponent("unrelated.txt").exists)
            } else if targetKind == "file" {
                XCTAssertEqual(try String(contentsOf: original, encoding: .utf8), "keep")
            } else {
                XCTAssertEqual(try pathKind(at: original), .symbolicLink)
            }
        }
    }

    func testPublishFailureRestoresOriginalsAndRemovesNewPackages() throws {
        let temporary = try TemporaryDirectory()
        let service = serviceWithPublishFailure()
        _ = try personalCheckout(in: temporary.url)
        let source = try XCTUnwrap(service.snapshot(home: temporary.url).sources.first(where: \.writable))
        let incomingRoot = temporary.url.appendingPathComponent("incoming")
        let packages = try ["new", "first", "second"].map {
            try makePackage(name: $0, root: incomingRoot, body: "incoming")
        }
        for name in ["first", "second"] {
            _ = try makePackage(name: name, root: source.root, body: "original")
        }
        let approval = try conflicts { try service.importResources(from: packages, to: source) }

        XCTAssertThrowsError(
            try service.importResources(from: packages, to: source, replacing: approval)
        ) { error in
            guard case JingyanLibraryError.fileOperation(let message) = error else {
                return XCTFail("Expected injected fileOperation, got \(error)")
            }
            XCTAssertTrue(message.contains("injected publish failure"))
        }

        XCTAssertFalse(source.root.appendingPathComponent("new").exists)
        for name in ["first", "second"] {
            XCTAssertEqual(try attachment(in: source.root.appendingPathComponent(name)), "original")
        }
        try assertNoTransactionFolders(in: source.root)
    }

    func testRollbackFailureKeepsOriginalBackupAndReportsRecoveryPath() throws {
        let temporary = try TemporaryDirectory()
        let service = serviceWithPublishFailure(failRestore: true)
        _ = try personalCheckout(in: temporary.url)
        let source = try XCTUnwrap(service.snapshot(home: temporary.url).sources.first(where: \.writable))
        let incomingRoot = temporary.url.appendingPathComponent("incoming")
        let packages = try ["first", "second"].map {
            try makePackage(name: $0, root: incomingRoot, body: "incoming")
        }
        for name in ["first", "second"] {
            _ = try makePackage(name: name, root: source.root, body: "original")
        }
        let approval = try conflicts { try service.importResources(from: packages, to: source) }
        var failureMessage = ""

        XCTAssertThrowsError(
            try service.importResources(from: packages, to: source, replacing: approval)
        ) { error in
            guard case JingyanLibraryError.fileOperation(let message) = error else {
                return XCTFail("Expected rollback fileOperation, got \(error)")
            }
            failureMessage = message
        }

        let backupRoot = try XCTUnwrap(
            FileManager.default.contentsOfDirectory(at: source.root.deletingLastPathComponent(),
                                                     includingPropertiesForKeys: nil)
                .first { $0.lastPathComponent.hasPrefix(".jingyan-import-backup-") }
        )
        let recoveryPath = try XCTUnwrap(failureMessage.components(separatedBy: "Recovery copies remain at ").last)
        let recoveryURL = URL(fileURLWithPath: recoveryPath, isDirectory: true)
        XCTAssertEqual(
            recoveryURL.standardizedFileURL.resolvingSymlinksInPath(),
            backupRoot.standardizedFileURL.resolvingSymlinksInPath()
        )
        XCTAssertTrue(recoveryURL.exists)
        XCTAssertEqual(try attachment(in: backupRoot.appendingPathComponent("first")), "original")
        XCTAssertEqual(try attachment(in: source.root.appendingPathComponent("second")), "original")
    }

    func testChangedConflictDuringBackupRestoresPriorOriginalAndReportsEveryConflict() throws {
        let temporary = try TemporaryDirectory()
        let service = JingyanLibraryService(
            trashResource: { throw JingyanLibraryError.fileOperation("unexpected trash operation: \($0)") },
            moveResource: { source, destination in
                try FileManager.default.moveItem(at: source, to: destination)
                if source.lastPathComponent == "first"
                    && destination.deletingLastPathComponent().lastPathComponent
                        .hasPrefix(".jingyan-import-backup-") {
                    let changedAttachment = source.deletingLastPathComponent()
                        .appendingPathComponent("second/attachment.txt")
                    try Data("changed during backup".utf8).write(to: changedAttachment)
                }
            }
        )
        _ = try personalCheckout(in: temporary.url)
        let source = try XCTUnwrap(service.snapshot(home: temporary.url).sources.first(where: \.writable))
        let incomingRoot = temporary.url.appendingPathComponent("incoming")
        let packages = try ["first", "second", "new"].map {
            try makePackage(name: $0, root: incomingRoot, body: "incoming")
        }
        for name in ["first", "second"] {
            _ = try makePackage(name: name, root: source.root, body: "original")
        }
        let approval = try conflicts { try service.importResources(from: packages, to: source) }

        let refreshed = try conflicts {
            try service.importResources(from: packages, to: source, replacing: approval)
        }

        XCTAssertEqual(refreshed.map(\.packageName), ["first", "second"])
        XCTAssertNotEqual(refreshed.last?.existingFingerprint, approval.last?.existingFingerprint)
        XCTAssertEqual(try attachment(in: source.root.appendingPathComponent("first")), "original")
        XCTAssertEqual(
            try attachment(in: source.root.appendingPathComponent("second")),
            "changed during backup"
        )
        XCTAssertFalse(source.root.appendingPathComponent("new").exists)
        try assertNoTransactionFolders(in: source.root)
    }

    private func serviceWithPublishFailure(failRestore: Bool = false) -> JingyanLibraryService {
        JingyanLibraryService(
            trashResource: { throw JingyanLibraryError.fileOperation("unexpected trash operation: \($0)") },
            moveResource: { source, destination in
                let parentName = source.deletingLastPathComponent().lastPathComponent
                let backup = parentName.hasPrefix(".jingyan-import-backup-")
                if parentName.hasPrefix(".jingyan-import-") && !backup
                    && source.lastPathComponent == "second" {
                    throw JingyanLibraryError.fileOperation("injected publish failure")
                }
                if failRestore && backup && source.lastPathComponent == "first" {
                    throw JingyanLibraryError.fileOperation("injected restore failure")
                }
                try FileManager.default.moveItem(at: source, to: destination)
            }
        )
    }

    private func conflicts<T>(_ operation: () throws -> T) throws -> [JingyanImportConflict] {
        do {
            _ = try operation()
            XCTFail("Expected import conflicts")
        } catch JingyanLibraryError.importConflicts(let conflicts) {
            return conflicts
        }
        return []
    }

    private func assertNoTransactionFolders(in root: URL) throws {
        let children = try FileManager.default.contentsOfDirectory(atPath: root.deletingLastPathComponent().path)
        XCTAssertFalse(children.contains { $0.hasPrefix(".jingyan-import-") })
    }

    private func makePackage(
        name: String,
        root: URL,
        body: String,
        resourceType: JingyanResourceType = .jingyan
    ) throws -> URL {
        let package = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        let metadata = resourceType == .jingyan
            ? "id: \(name)\ntitle: \(name)\nkind: solution"
            : "name: \(name)\ndescription: Test import replacement"
        let manifestName = resourceType == .jingyan ? "JINGYAN.md" : "SKILL.md"
        try Data("---\n\(metadata)\n---\n\n\(body)\n".utf8).write(
            to: package.appendingPathComponent(manifestName)
        )
        try Data(body.utf8).write(to: package.appendingPathComponent("attachment.txt"))
        return package
    }

    private func attachment(in package: URL) throws -> String {
        try String(contentsOf: package.appendingPathComponent("attachment.txt"), encoding: .utf8)
    }
}
