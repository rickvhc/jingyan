import Foundation
import XCTest
@testable import JingyanInstallerCore

final class JingyanLibraryServiceTests: XCTestCase {

    func testSnapshotAcceptsFailureJingyanKind() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let root = home.appendingPathComponent(".jingyan", isDirectory: true)
        _ = try makeJingyan(
            named: "failed-route",
            title: "Failed route",
            kind: .failure,
            in: root,
            failureReason: "The API rejects this mode.",
            failureReasonConfidence: "confirmed",
            body: "# Failed route\n\n## Why it failed\n\nThe API rejects this mode."
        )

        let document = try XCTUnwrap(
            JingyanLibraryService().snapshot(home: home).documents.first
        )

        XCTAssertEqual(document.kind, "failure")
        XCTAssertEqual(document.resourceType, .jingyan)
        XCTAssertEqual(document.failureReason, "The API rejects this mode.")
        XCTAssertEqual(document.failureReasonConfidence, .confirmed)
    }

    func testSnapshotRejectsFailureWithoutReason() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let root = home.appendingPathComponent(".jingyan", isDirectory: true)
        _ = try makeJingyan(
            named: "missing-reason",
            title: "Missing reason",
            kind: .failure,
            in: root,
            failureReasonConfidence: "confirmed"
        )

        let documents = try JingyanLibraryService().snapshot(home: home).documents

        XCTAssertTrue(documents.isEmpty)
    }

    func testSnapshotRejectsFailureWithoutReasonConfidence() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let root = home.appendingPathComponent(".jingyan", isDirectory: true)
        _ = try makeJingyan(
            named: "missing-confidence",
            title: "Missing confidence",
            kind: .failure,
            in: root,
            failureReason: "The API rejects this mode."
        )

        let documents = try JingyanLibraryService().snapshot(home: home).documents

        XCTAssertTrue(documents.isEmpty)
    }

    func testSnapshotRejectsUnsupportedFailureReasonConfidence() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let root = home.appendingPathComponent(".jingyan", isDirectory: true)
        _ = try makeJingyan(
            named: "unsupported-confidence",
            title: "Unsupported confidence",
            kind: .failure,
            in: root,
            failureReason: "The API rejects this mode.",
            failureReasonConfidence: "maybe"
        )

        let documents = try JingyanLibraryService().snapshot(home: home).documents

        XCTAssertTrue(documents.isEmpty)
    }

    func testSnapshotSortsByManifestTimeAndSeparatesMarkdownBody() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let root = home.appendingPathComponent(".jingyan", isDirectory: true)
        _ = try makeJingyan(
            named: "older",
            title: "Older jingyan",
            kind: .solution,
            in: root,
            updatedAt: "2026-08-10",
            body: "# Older jingyan\n\nUse **carefully**."
        )
        _ = try makeJingyan(
            named: "newer",
            title: "Newer jingyan",
            kind: .workflow,
            in: root,
            updatedAt: "2026-08-12",
            body: "# Newer jingyan\n\n1. First\n2. Second"
        )

        let documents = try JingyanLibraryService().snapshot(home: home).documents

        XCTAssertEqual(documents.map(\.title), ["Newer jingyan", "Older jingyan"])
        XCTAssertEqual(documents.first?.markdownBody, "# Newer jingyan\n\n1. First\n2. Second\n")
        XCTAssertFalse(documents.first?.markdownBody.contains("updated_at") == true)
        XCTAssertGreaterThan(
            try XCTUnwrap(documents.first?.sortDate),
            try XCTUnwrap(documents.last?.sortDate)
        )
    }

    func testSkillsSortByManifestModificationTimeWhenMetadataHasNoDate() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let root = home.appendingPathComponent(".jingyan", isDirectory: true)
        try makeSkill(named: "older-skill", in: root)
        try makeSkill(named: "newer-skill", in: root)
        let older = root.appendingPathComponent("older-skill/SKILL.md")
        let newer = root.appendingPathComponent("newer-skill/SKILL.md")
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 1_700_000_000)],
            ofItemAtPath: older.path
        )
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 1_800_000_000)],
            ofItemAtPath: newer.path
        )

        let documents = try JingyanLibraryService().snapshot(home: home).documents

        XCTAssertEqual(documents.map(\.title), ["newer-skill", "older-skill"])
    }

    func testSnapshotHidesOnlyTheBuiltInGlobalJingyanSkill() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let globalRoot = home.appendingPathComponent(".jingyan", isDirectory: true)
        let project = temporary.url.appendingPathComponent("SampleProject", isDirectory: true)
        let projectRoot = project.appendingPathComponent("docs/jingyan", isDirectory: true)
        try makeSkill(named: "jingyan", in: globalRoot)
        try makeSkill(named: "visible-skill", in: globalRoot)
        try makeSkill(named: "jingyan", in: projectRoot)

        let registry: [String: Any] = [
            "version": 1,
            "projects": [[
                "name": "Sample Project",
                "root": project.path,
                "jingyan": "docs/jingyan",
                "last_seen_at": "2026-08-19T10:00:00+08:00",
            ]],
        ]
        let registryData = try JSONSerialization.data(
            withJSONObject: registry,
            options: [.prettyPrinted, .sortedKeys]
        )
        try registryData.write(to: globalRoot.appendingPathComponent(".projects.json"))

        let documents = try JingyanLibraryService().snapshot(home: home).documents

        XCTAssertEqual(documents.map(\.title).sorted(), ["jingyan", "visible-skill"])
        XCTAssertEqual(
            documents.first { $0.title == "jingyan" }?.source.kind,
            .project
        )
        XCTAssertEqual(
            documents.first { $0.title == "visible-skill" }?.source.kind,
            .global
        )
    }

    func testSnapshotDiscoversGlobalAndRegisteredProjectResources() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let globalRoot = home.appendingPathComponent(".jingyan", isDirectory: true)
        let project = temporary.url.appendingPathComponent("SampleProject", isDirectory: true)
        let projectRoot = project.appendingPathComponent("docs/jingyan", isDirectory: true)

        try makeJingyan(
            named: "global-workflow",
            title: "Global workflow",
            kind: .workflow,
            in: globalRoot
        )
        try makeJingyan(
            named: "project-solution",
            title: "Project solution",
            kind: .solution,
            in: projectRoot
        )
        try makeSkill(named: "read-only-skill", in: globalRoot)

        try FileManager.default.createDirectory(at: globalRoot, withIntermediateDirectories: true)
        let registry: [String: Any] = [
            "version": 1,
            "projects": [[
                "name": "Sample Project",
                "root": project.path,
                "jingyan": "docs/jingyan",
                "last_seen_at": "2026-08-12T10:00:00+08:00",
            ]],
        ]
        let registryData = try JSONSerialization.data(
            withJSONObject: registry,
            options: [.prettyPrinted, .sortedKeys]
        )
        try registryData.write(to: globalRoot.appendingPathComponent(".projects.json"))

        let snapshot = try JingyanLibraryService().snapshot(home: home)

        XCTAssertEqual(snapshot.sources.map(\.name), ["Global", "Sample Project"])
        XCTAssertEqual(Set(snapshot.documents.map(\.title)), [
            "Global workflow",
            "Project solution",
            "read-only-skill",
        ])
        XCTAssertEqual(
            snapshot.documents.first { $0.title == "Global workflow" }?.kind,
            "workflow"
        )
        XCTAssertEqual(
            snapshot.documents.first { $0.title == "Project solution" }?.source.name,
            "Sample Project"
        )
        XCTAssertEqual(
            snapshot.documents.first { $0.title == "read-only-skill" }?.resourceType,
            .skill
        )
    }

    func testDeleteSendsWholeJingyanPackageToTrashOperation() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let root = try personalCheckout(in: home)
        let trashRoot = temporary.url.appendingPathComponent("system-trash", isDirectory: true)
        let manifest = try makeJingyan(
            named: "recoverable-delete",
            title: "Recoverable delete",
            kind: .template,
            in: root
        )
        let attachment = manifest.deletingLastPathComponent().appendingPathComponent("example.txt")
        try Data("preserve attachment".utf8).write(to: attachment)
        let service = JingyanLibraryService(trashResource: { package in
            try FileManager.default.createDirectory(
                at: trashRoot,
                withIntermediateDirectories: true
            )
            let target = trashRoot.appendingPathComponent(package.lastPathComponent)
            try FileManager.default.moveItem(at: package, to: target)
            return target
        })
        let document = try XCTUnwrap(service.snapshot(home: home).documents.first)

        let trash = try service.delete(document)

        XCTAssertFalse(document.packageURL.exists)
        XCTAssertEqual(
            trash.path,
            trashRoot.appendingPathComponent("recoverable-delete").path
        )
        XCTAssertEqual(
            try String(contentsOf: trash.appendingPathComponent("example.txt"), encoding: .utf8),
            "preserve attachment"
        )
    }

    func testDeleteSendsWholeSkillPackageToTrashOperation() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let root = try personalCheckout(in: home)
        let trashRoot = temporary.url.appendingPathComponent("system-trash", isDirectory: true)
        try makeSkill(named: "removable-skill", in: root)
        let service = JingyanLibraryService(trashResource: { package in
            try FileManager.default.createDirectory(
                at: trashRoot,
                withIntermediateDirectories: true
            )
            let target = trashRoot.appendingPathComponent(package.lastPathComponent)
            try FileManager.default.moveItem(at: package, to: target)
            return target
        })
        let document = try XCTUnwrap(service.snapshot(home: home).documents.first)

        let trash = try service.delete(document)

        XCTAssertFalse(document.packageURL.exists)
        XCTAssertEqual(
            trash.path,
            trashRoot.appendingPathComponent("removable-skill").path
        )
        XCTAssertTrue(trash.appendingPathComponent("SKILL.md").isFile)
    }

    func testExportCopiesCompleteJingyanPackageWithoutOverwriting() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let root = home.appendingPathComponent(".jingyan", isDirectory: true)
        let destination = temporary.url.appendingPathComponent("exports", isDirectory: true)
        let manifest = try makeJingyan(
            named: "exported-workflow",
            title: "Exported workflow",
            kind: .workflow,
            in: root
        )
        try Data("complete attachment".utf8).write(
            to: manifest.deletingLastPathComponent().appendingPathComponent("example.txt")
        )
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let service = JingyanLibraryService()
        let document = try XCTUnwrap(service.snapshot(home: home).documents.first)

        let exported = try service.exportResource(document, to: destination)

        XCTAssertEqual(exported.path, destination.appendingPathComponent("exported-workflow").path)
        XCTAssertTrue(document.packageURL.exists)
        XCTAssertEqual(
            try String(contentsOf: exported.appendingPathComponent("example.txt"), encoding: .utf8),
            "complete attachment"
        )
        XCTAssertThrowsError(try service.exportResource(document, to: destination)) { error in
            guard case JingyanLibraryError.alreadyExists = error else {
                return XCTFail("Expected alreadyExists, got \(error)")
            }
        }
    }

    func testExportArchiveContainsOneTopLevelPackageForSingleResource() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let root = home.appendingPathComponent(".jingyan", isDirectory: true)
        let manifest = try makeJingyan(
            named: "single-export",
            title: "Single export",
            kind: .workflow,
            in: root
        )
        try Data("attachment".utf8).write(
            to: manifest.deletingLastPathComponent().appendingPathComponent("example.txt")
        )
        let archive = temporary.url.appendingPathComponent("single-export.zip")
        let extracted = temporary.url.appendingPathComponent("single-extracted", isDirectory: true)
        let service = JingyanLibraryService()
        let document = try XCTUnwrap(service.snapshot(home: home).documents.first)

        let exported = try service.exportArchive([document], to: archive)
        try extractZip(exported, to: extracted)
        let topLevelNames = try FileManager.default.contentsOfDirectory(
            at: extracted,
            includingPropertiesForKeys: nil
        ).map(\.lastPathComponent)

        XCTAssertEqual(exported, archive)
        XCTAssertEqual(topLevelNames, ["single-export"])
        XCTAssertTrue(extracted.appendingPathComponent("single-export/JINGYAN.md").isFile)
        XCTAssertEqual(
            try String(
                contentsOf: extracted.appendingPathComponent("single-export/example.txt"),
                encoding: .utf8
            ),
            "attachment"
        )
    }

    func testExportArchiveContainsMultipleTopLevelPackagesForBatch() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let root = home.appendingPathComponent(".jingyan", isDirectory: true)
        _ = try makeJingyan(
            named: "batch-export-jingyan",
            title: "Batch export Jingyan",
            kind: .solution,
            in: root
        )
        try makeSkill(named: "batch-export-skill", in: root)
        let archive = temporary.url.appendingPathComponent("Jingyan-Export.zip")
        let extracted = temporary.url.appendingPathComponent("batch-extracted", isDirectory: true)
        let service = JingyanLibraryService()
        let documents = try service.snapshot(home: home).documents

        _ = try service.exportArchive(documents, to: archive)
        try extractZip(archive, to: extracted)
        let topLevelNames = try FileManager.default.contentsOfDirectory(
            at: extracted,
            includingPropertiesForKeys: nil
        ).map(\.lastPathComponent)

        XCTAssertEqual(Set(topLevelNames), ["batch-export-jingyan", "batch-export-skill"])
        XCTAssertTrue(
            extracted.appendingPathComponent("batch-export-jingyan/JINGYAN.md").isFile
        )
        XCTAssertTrue(extracted.appendingPathComponent("batch-export-skill/SKILL.md").isFile)
    }

    func testExportArchivePreservesShortPackageNamesAndNestedAttachments() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let root = home.appendingPathComponent(".jingyan", isDirectory: true)
        let manifest = try makeJingyan(named: "a", title: "Short name", kind: .solution, in: root)
        let package = manifest.deletingLastPathComponent()
        let attachmentPath = "assets/示例/attachment.bin"
        let attachment = package.appendingPathComponent(attachmentPath)
        let contents = Data([0, 1, 127, 128, 255])
        try FileManager.default.createDirectory(
            at: attachment.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try contents.write(to: attachment)
        try FileManager.default.createDirectory(
            at: package.appendingPathComponent("empty", isDirectory: true),
            withIntermediateDirectories: false
        )
        let service = JingyanLibraryService()
        let document = try XCTUnwrap(service.snapshot(home: home).documents.first)
        let archive = temporary.url.appendingPathComponent("a.zip")
        let extracted = temporary.url.appendingPathComponent("extracted", isDirectory: true)

        _ = try service.exportArchive([document], to: archive)
        try extractZip(archive, to: extracted)

        let exportedPackage = extracted.appendingPathComponent("a", isDirectory: true)
        XCTAssertEqual(
            try Data(contentsOf: exportedPackage.appendingPathComponent("JINGYAN.md")),
            try Data(contentsOf: manifest)
        )
        XCTAssertEqual(
            try Data(contentsOf: exportedPackage.appendingPathComponent(attachmentPath)),
            contents
        )
        XCTAssertEqual(try pathKind(at: exportedPackage.appendingPathComponent("empty")), .directory)
        XCTAssertEqual(try Data(contentsOf: attachment), contents)
    }

    func testBatchExportArchivePreservesShortJingyanAndSkillPackageNames() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let root = home.appendingPathComponent(".jingyan", isDirectory: true)
        _ = try makeJingyan(named: "a", title: "Short name", kind: .solution, in: root)
        try makeSkill(named: "b", in: root)
        let service = JingyanLibraryService()
        let documents = try service.snapshot(home: home).documents
        let archive = temporary.url.appendingPathComponent("batch.zip")
        let extracted = temporary.url.appendingPathComponent("extracted", isDirectory: true)

        _ = try service.exportArchive(documents, to: archive)
        try extractZip(archive, to: extracted)

        let names = try FileManager.default.contentsOfDirectory(
            at: extracted, includingPropertiesForKeys: nil
        ).map(\.lastPathComponent)
        XCTAssertEqual(Set(names), ["a", "b"])
        for relativePath in ["a/JINGYAN.md", "b/SKILL.md"] {
            XCTAssertEqual(
                try Data(contentsOf: extracted.appendingPathComponent(relativePath)),
                try Data(contentsOf: root.appendingPathComponent(relativePath))
            )
        }
    }

    func testImportArchivePreservesShortPackageNamesAndNestedAttachments() throws {
        let temporary = try TemporaryDirectory()
        let incoming = temporary.url.appendingPathComponent("incoming", isDirectory: true)
        try makeSkill(named: "b", in: incoming)
        let attachmentPath = "b/references/示例.md"
        let attachment = incoming.appendingPathComponent(attachmentPath)
        let contents = Data("# Example\n\nA complete attachment.\n".utf8)
        try FileManager.default.createDirectory(
            at: attachment.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try contents.write(to: attachment)
        let archive = temporary.url.appendingPathComponent("b.zip")
        try createZip(from: incoming, at: archive)
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let service = JingyanLibraryService()
        _ = try personalCheckout(in: home)
        let source = try XCTUnwrap(service.snapshot(home: home).sources.first(where: \.writable))

        let imported = try service.importArchive(from: archive, to: source)

        XCTAssertEqual(imported.map(\.packageName), ["b"])
        XCTAssertEqual(
            try Data(contentsOf: source.root.appendingPathComponent(attachmentPath)),
            contents
        )
        XCTAssertEqual(
            try Data(contentsOf: source.root.appendingPathComponent("b/SKILL.md")),
            try Data(contentsOf: incoming.appendingPathComponent("b/SKILL.md"))
        )
    }

    func testExportCopiesCompleteSkillPackage() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let root = home.appendingPathComponent(".jingyan", isDirectory: true)
        let destination = temporary.url.appendingPathComponent("exports", isDirectory: true)
        try makeSkill(named: "exported-skill", in: root)
        try Data("skill attachment".utf8).write(
            to: root.appendingPathComponent("exported-skill/example.txt")
        )
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let service = JingyanLibraryService()
        let document = try XCTUnwrap(service.snapshot(home: home).documents.first)

        let exported = try service.exportResource(document, to: destination)

        XCTAssertTrue(exported.appendingPathComponent("SKILL.md").isFile)
        XCTAssertEqual(
            try String(contentsOf: exported.appendingPathComponent("example.txt"), encoding: .utf8),
            "skill attachment"
        )
    }

    func testExportRejectsSymbolicLinkAttachmentsWithoutCreatingTarget() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let root = home.appendingPathComponent(".jingyan", isDirectory: true)
        let destination = temporary.url.appendingPathComponent("exports", isDirectory: true)
        let manifest = try makeJingyan(
            named: "linked-export",
            title: "Linked export",
            kind: .solution,
            in: root
        )
        let outside = temporary.url.appendingPathComponent("outside.txt")
        try Data("outside".utf8).write(to: outside)
        try FileManager.default.createSymbolicLink(
            at: manifest.deletingLastPathComponent().appendingPathComponent("linked.txt"),
            withDestinationURL: outside
        )
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let service = JingyanLibraryService()
        let document = try XCTUnwrap(service.snapshot(home: home).documents.first)

        XCTAssertThrowsError(try service.exportResource(document, to: destination))
        XCTAssertFalse(destination.appendingPathComponent("linked-export").exists)
    }

    func testBatchExportCopiesCompleteJingyanAndSkillPackages() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let root = home.appendingPathComponent(".jingyan", isDirectory: true)
        let destination = temporary.url.appendingPathComponent("exports", isDirectory: true)
        _ = try makeJingyan(
            named: "batch-jingyan",
            title: "Batch jingyan",
            kind: .workflow,
            in: root
        )
        try makeSkill(named: "batch-skill", in: root)
        try Data("jingyan attachment".utf8).write(
            to: root.appendingPathComponent("batch-jingyan/example.txt")
        )
        try Data("skill attachment".utf8).write(
            to: root.appendingPathComponent("batch-skill/example.txt")
        )
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let service = JingyanLibraryService()
        let documents = try service.snapshot(home: home).documents

        let exported = try service.exportResources(documents, to: destination)

        XCTAssertEqual(Set(exported.map(\.lastPathComponent)), ["batch-jingyan", "batch-skill"])
        XCTAssertTrue(destination.appendingPathComponent("batch-jingyan/JINGYAN.md").isFile)
        XCTAssertTrue(destination.appendingPathComponent("batch-skill/SKILL.md").isFile)
        XCTAssertTrue(root.appendingPathComponent("batch-jingyan/JINGYAN.md").isFile)
        XCTAssertTrue(root.appendingPathComponent("batch-skill/SKILL.md").isFile)
    }

    func testBatchExportRejectsExistingTargetBeforeWritingAnyPackage() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let root = home.appendingPathComponent(".jingyan", isDirectory: true)
        let destination = temporary.url.appendingPathComponent("exports", isDirectory: true)
        _ = try makeJingyan(
            named: "available-package",
            title: "Available package",
            kind: .solution,
            in: root
        )
        try makeSkill(named: "conflicting-package", in: root)
        try FileManager.default.createDirectory(
            at: destination.appendingPathComponent("conflicting-package"),
            withIntermediateDirectories: true
        )
        let service = JingyanLibraryService()
        let documents = try service.snapshot(home: home).documents

        XCTAssertThrowsError(try service.exportResources(documents, to: destination)) { error in
            guard case JingyanLibraryError.alreadyExists = error else {
                return XCTFail("Expected alreadyExists, got \(error)")
            }
        }
        XCTAssertFalse(destination.appendingPathComponent("available-package").exists)
    }

    func testImportCopiesACompleteResourceAndRejectsDuplicatePackageName() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let incomingRoot = temporary.url.appendingPathComponent("incoming", isDirectory: true)
        let manifest = try makeJingyan(
            named: "imported-workflow",
            title: "Imported workflow",
            kind: .workflow,
            in: incomingRoot,
            updatedAt: "2026-08-12",
            body: "# Imported workflow\n\nImported body."
        )
        try Data("attachment".utf8).write(
            to: manifest.deletingLastPathComponent().appendingPathComponent("example.txt")
        )
        let service = JingyanLibraryService()
        _ = try personalCheckout(in: home)
        let source = try XCTUnwrap(service.snapshot(home: home).sources.first(where: \.writable))

        let imported = try service.importResource(
            from: manifest.deletingLastPathComponent(),
            to: source
        )

        XCTAssertEqual(imported.title, "Imported workflow")
        XCTAssertEqual(
            try String(
                contentsOf: imported.packageURL.appendingPathComponent("example.txt"),
                encoding: .utf8
            ),
            "attachment"
        )
        XCTAssertTrue(manifest.isFile)
        XCTAssertThrowsError(
            try service.importResource(
                from: manifest.deletingLastPathComponent(),
                to: source
            )
        ) { error in
            guard case JingyanLibraryError.importConflicts = error else {
                return XCTFail("Expected importConflicts, got \(error)")
            }
        }
    }

    func testImportAcceptsACompleteSkillPackage() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let incomingRoot = temporary.url.appendingPathComponent("incoming", isDirectory: true)
        try makeSkill(named: "imported-skill", in: incomingRoot)
        let package = incomingRoot.appendingPathComponent(
            "imported-skill",
            isDirectory: true
        )
        let service = JingyanLibraryService()
        _ = try personalCheckout(in: home)
        let source = try XCTUnwrap(service.snapshot(home: home).sources.first(where: \.writable))

        let imported = try service.importResource(from: package, to: source)

        XCTAssertEqual(imported.resourceType, .skill)
        XCTAssertEqual(imported.title, "imported-skill")
        XCTAssertTrue(imported.packageURL.appendingPathComponent("SKILL.md").isFile)
    }

    func testBatchImportCopiesEveryCompletePackage() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let incomingRoot = temporary.url.appendingPathComponent("incoming", isDirectory: true)
        let jingyanManifest = try makeJingyan(
            named: "batch-import-jingyan",
            title: "Batch import jingyan",
            kind: .workflow,
            in: incomingRoot
        )
        try makeSkill(named: "batch-import-skill", in: incomingRoot)
        try Data("attachment".utf8).write(
            to: jingyanManifest.deletingLastPathComponent().appendingPathComponent("example.txt")
        )
        let service = JingyanLibraryService()
        _ = try personalCheckout(in: home)
        let source = try XCTUnwrap(service.snapshot(home: home).sources.first(where: \.writable))
        let packages = [
            incomingRoot.appendingPathComponent("batch-import-jingyan", isDirectory: true),
            incomingRoot.appendingPathComponent("batch-import-skill", isDirectory: true),
        ]

        let imported = try service.importResources(from: packages, to: source)

        XCTAssertEqual(imported.map(\.packageName), [
            "batch-import-jingyan",
            "batch-import-skill",
        ])
        XCTAssertTrue(source.root.appendingPathComponent(
            "batch-import-jingyan/example.txt"
        ).isFile)
        XCTAssertTrue(source.root.appendingPathComponent(
            "batch-import-skill/SKILL.md"
        ).isFile)
    }

    func testImportArchiveCopiesSingleTopLevelPackage() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let incomingRoot = temporary.url.appendingPathComponent("incoming", isDirectory: true)
        let manifest = try makeJingyan(
            named: "single-import",
            title: "Single import",
            kind: .template,
            in: incomingRoot
        )
        try Data("attachment".utf8).write(
            to: manifest.deletingLastPathComponent().appendingPathComponent("example.txt")
        )
        let archive = temporary.url.appendingPathComponent("single-import.zip")
        try createZip(from: incomingRoot, at: archive)
        let service = JingyanLibraryService()
        _ = try personalCheckout(in: home)
        let source = try XCTUnwrap(service.snapshot(home: home).sources.first(where: \.writable))

        let imported = try service.importArchive(from: archive, to: source)

        XCTAssertEqual(imported.map(\.packageName), ["single-import"])
        XCTAssertTrue(source.root.appendingPathComponent("single-import/JINGYAN.md").isFile)
        XCTAssertEqual(
            try String(
                contentsOf: source.root.appendingPathComponent("single-import/example.txt"),
                encoding: .utf8
            ),
            "attachment"
        )
        XCTAssertTrue(archive.isFile)
    }

    func testImportArchiveCopiesMultipleTopLevelPackages() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let incomingRoot = temporary.url.appendingPathComponent("incoming", isDirectory: true)
        _ = try makeJingyan(
            named: "batch-import-archive-jingyan",
            title: "Batch import archive Jingyan",
            kind: .workflow,
            in: incomingRoot
        )
        try makeSkill(named: "batch-import-archive-skill", in: incomingRoot)
        let archive = temporary.url.appendingPathComponent("batch-import.zip")
        try createZip(from: incomingRoot, at: archive)
        let service = JingyanLibraryService()
        _ = try personalCheckout(in: home)
        let source = try XCTUnwrap(service.snapshot(home: home).sources.first(where: \.writable))

        let imported = try service.importArchive(from: archive, to: source)

        XCTAssertEqual(Set(imported.map(\.packageName)), [
            "batch-import-archive-jingyan",
            "batch-import-archive-skill",
        ])
        XCTAssertTrue(
            source.root.appendingPathComponent("batch-import-archive-jingyan/JINGYAN.md").isFile
        )
        XCTAssertTrue(
            source.root.appendingPathComponent("batch-import-archive-skill/SKILL.md").isFile
        )
    }

    func testImportArchiveRejectsRootFilesWithoutImportingValidPackages() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let incomingRoot = temporary.url.appendingPathComponent("incoming", isDirectory: true)
        _ = try makeJingyan(
            named: "valid-but-not-imported",
            title: "Valid but not imported",
            kind: .solution,
            in: incomingRoot
        )
        try Data("root file".utf8).write(to: incomingRoot.appendingPathComponent("README.md"))
        let archive = temporary.url.appendingPathComponent("invalid-root.zip")
        try createZip(from: incomingRoot, at: archive)
        let service = JingyanLibraryService()
        _ = try personalCheckout(in: home)
        let source = try XCTUnwrap(service.snapshot(home: home).sources.first(where: \.writable))

        XCTAssertThrowsError(try service.importArchive(from: archive, to: source)) { error in
            guard case JingyanLibraryError.invalidDocument = error else {
                return XCTFail("Expected invalidDocument, got \(error)")
            }
        }
        XCTAssertFalse(source.root.appendingPathComponent("valid-but-not-imported").exists)
    }

    func testBatchImportRejectsConflictBeforeWritingAnyPackage() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let incomingRoot = temporary.url.appendingPathComponent("incoming", isDirectory: true)
        _ = try makeJingyan(
            named: "available-package",
            title: "Available package",
            kind: .solution,
            in: incomingRoot
        )
        try makeSkill(named: "conflicting-package", in: incomingRoot)
        let service = JingyanLibraryService()
        _ = try personalCheckout(in: home)
        let source = try XCTUnwrap(service.snapshot(home: home).sources.first(where: \.writable))
        try makeSkill(named: "conflicting-package", in: source.root)
        let packages = [
            incomingRoot.appendingPathComponent("available-package", isDirectory: true),
            incomingRoot.appendingPathComponent("conflicting-package", isDirectory: true),
        ]

        XCTAssertThrowsError(try service.importResources(from: packages, to: source)) { error in
            guard case JingyanLibraryError.importConflicts = error else {
                return XCTFail("Expected importConflicts, got \(error)")
            }
        }
        XCTAssertFalse(source.root.appendingPathComponent("available-package").exists)
        XCTAssertTrue(source.root.appendingPathComponent("conflicting-package/SKILL.md").isFile)
    }

    func testBatchImportRejectsInvalidPackageBeforeWritingAnyPackage() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let incomingRoot = temporary.url.appendingPathComponent("incoming", isDirectory: true)
        _ = try makeJingyan(
            named: "valid-package",
            title: "Valid package",
            kind: .solution,
            in: incomingRoot
        )
        let invalidPackage = incomingRoot.appendingPathComponent(
            "invalid-package",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: invalidPackage,
            withIntermediateDirectories: true
        )
        try Data("not a resource".utf8).write(
            to: invalidPackage.appendingPathComponent("README.md")
        )
        let service = JingyanLibraryService()
        _ = try personalCheckout(in: home)
        let source = try XCTUnwrap(service.snapshot(home: home).sources.first(where: \.writable))
        let packages = [
            incomingRoot.appendingPathComponent("valid-package", isDirectory: true),
            invalidPackage,
        ]

        XCTAssertThrowsError(try service.importResources(from: packages, to: source)) { error in
            guard case JingyanLibraryError.invalidDocument = error else {
                return XCTFail("Expected invalidDocument, got \(error)")
            }
        }
        XCTAssertFalse(source.root.appendingPathComponent("valid-package").exists)
        XCTAssertFalse(source.root.appendingPathComponent("invalid-package").exists)
    }

    func testImportRejectsSymbolicLinkAttachmentsWithoutCreatingTarget() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let incomingRoot = temporary.url.appendingPathComponent("incoming", isDirectory: true)
        let manifest = try makeJingyan(
            named: "linked-resource",
            title: "Linked resource",
            kind: .solution,
            in: incomingRoot
        )
        let outside = temporary.url.appendingPathComponent("outside.txt")
        try Data("outside".utf8).write(to: outside)
        try FileManager.default.createSymbolicLink(
            at: manifest.deletingLastPathComponent().appendingPathComponent("linked.txt"),
            withDestinationURL: outside
        )
        let service = JingyanLibraryService()
        _ = try personalCheckout(in: home)
        let source = try XCTUnwrap(service.snapshot(home: home).sources.first(where: \.writable))

        XCTAssertThrowsError(
            try service.importResource(
                from: manifest.deletingLastPathComponent(),
                to: source
            )
        )
        XCTAssertFalse(
            source.root.appendingPathComponent("linked-resource", isDirectory: true).exists
        )
    }

    func testSnapshotIgnoresSymbolicLinkPackages() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let root = home.appendingPathComponent(".jingyan", isDirectory: true)
        let outside = temporary.url.appendingPathComponent("outside", isDirectory: true)
        _ = try makeJingyan(
            named: "outside-jingyan",
            title: "Outside jingyan",
            kind: .solution,
            in: outside
        )
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("linked-jingyan"),
            withDestinationURL: outside.appendingPathComponent("outside-jingyan")
        )

        let snapshot = try JingyanLibraryService().snapshot(home: home)

        XCTAssertTrue(snapshot.documents.isEmpty)
    }

    func testProjectSourceCannotEscapeThroughAnIntermediateSymbolicLink() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let globalRoot = home.appendingPathComponent(".jingyan", isDirectory: true)
        let project = temporary.url.appendingPathComponent("Project", isDirectory: true)
        let projectDocs = project.appendingPathComponent("docs", isDirectory: true)
        let outside = temporary.url.appendingPathComponent("outside", isDirectory: true)
        _ = try makeJingyan(
            named: "outside-jingyan",
            title: "Outside jingyan",
            kind: .solution,
            in: outside
        )
        try FileManager.default.createDirectory(at: globalRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: projectDocs, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: projectDocs.appendingPathComponent("jingyan"),
            withDestinationURL: outside
        )
        let registry: [String: Any] = [
            "version": 1,
            "projects": [[
                "name": "Escaping Project",
                "root": project.path,
                "jingyan": "docs/jingyan",
                "last_seen_at": "2026-08-12T10:00:00+08:00",
            ]],
        ]
        try JSONSerialization.data(withJSONObject: registry).write(
            to: globalRoot.appendingPathComponent(".projects.json")
        )

        XCTAssertThrowsError(try JingyanLibraryService().snapshot(home: home)) { error in
            guard case JingyanLibraryError.invalidRegistry = error else {
                return XCTFail("Expected invalidRegistry, got \(error)")
            }
        }
    }

    func testMissingRegisteredProjectCannotBeRecreatedByTheManager() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let globalRoot = home.appendingPathComponent(".jingyan", isDirectory: true)
        let missingProject = temporary.url.appendingPathComponent("MissingProject")
        let incomingRoot = temporary.url.appendingPathComponent("incoming", isDirectory: true)
        let incomingManifest = try makeJingyan(
            named: "must-not-be-imported",
            title: "Must not be imported",
            kind: .solution,
            in: incomingRoot
        )
        try FileManager.default.createDirectory(at: globalRoot, withIntermediateDirectories: true)
        let registry: [String: Any] = [
            "version": 1,
            "projects": [[
                "name": "Missing Project",
                "root": missingProject.path,
                "jingyan": "docs/jingyan",
                "last_seen_at": "2026-08-12T10:00:00+08:00",
            ]],
        ]
        try JSONSerialization.data(withJSONObject: registry).write(
            to: globalRoot.appendingPathComponent(".projects.json")
        )
        let service = JingyanLibraryService()
        let projectSource = try XCTUnwrap(
            service.snapshot(home: home).sources.first { $0.kind == .project }
        )

        XCTAssertFalse(projectSource.available)
        XCTAssertThrowsError(
            try service.importResource(
                from: incomingManifest.deletingLastPathComponent(),
                to: projectSource
            )
        )
        XCTAssertFalse(missingProject.exists)
    }

    func testImportDoesNotRecreateAProjectSourceRemovedAfterRefresh() throws {
        let temporary = try TemporaryDirectory()
        let home = temporary.url.appendingPathComponent("home", isDirectory: true)
        let globalRoot = home.appendingPathComponent(".jingyan", isDirectory: true)
        let project = temporary.url.appendingPathComponent("Project", isDirectory: true)
        let projectLibrary = project.appendingPathComponent(
            "docs/jingyan",
            isDirectory: true
        )
        let incomingRoot = temporary.url.appendingPathComponent("incoming", isDirectory: true)
        let incomingManifest = try makeJingyan(
            named: "must-not-recreate-project",
            title: "Must not recreate project",
            kind: .solution,
            in: incomingRoot
        )
        try FileManager.default.createDirectory(
            at: projectLibrary,
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(at: globalRoot, withIntermediateDirectories: true)
        let registry: [String: Any] = [
            "version": 1,
            "projects": [[
                "name": "Project",
                "root": project.path,
                "jingyan": "docs/jingyan",
                "last_seen_at": "2026-08-12T10:00:00+08:00",
            ]],
        ]
        try JSONSerialization.data(withJSONObject: registry).write(
            to: globalRoot.appendingPathComponent(".projects.json")
        )
        let service = JingyanLibraryService()
        let projectSource = try XCTUnwrap(
            service.snapshot(home: home).sources.first { $0.kind == .project }
        )
        try FileManager.default.removeItem(at: project)

        XCTAssertThrowsError(
            try service.importResource(
                from: incomingManifest.deletingLastPathComponent(),
                to: projectSource
            )
        )
        XCTAssertFalse(project.exists)
    }

    @discardableResult
    private func makeJingyan(
        named name: String,
        title: String,
        kind: JingyanKind,
        in root: URL,
        updatedAt: String = "2026-08-12",
        failureReason: String? = nil,
        failureReasonConfidence: String? = nil,
        body: String? = nil
    ) throws -> URL {
        let package = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        let manifest = package.appendingPathComponent("JINGYAN.md")
        let failureMetadata = [
            failureReason.map { "failure_reason: \($0)" },
            failureReasonConfidence.map { "failure_reason_confidence: \($0)" },
        ]
        .compactMap { $0 }
        .joined(separator: "\n")
        let contents = """
        ---
        id: \(UUID().uuidString.lowercased())
        title: \(title)
        created_at: 2026-08-10
        updated_at: \(updatedAt)
        kind: \(kind.rawValue)
        \(failureMetadata)
        ---

        \(body ?? "# \(title)")
        """
        try Data((contents + "\n").utf8).write(to: manifest)
        return manifest
    }

    private func makeSkill(named name: String, in root: URL) throws {
        let package = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        let contents = """
        ---
        name: \(name)
        description: Use when testing the library UI.
        ---

        # \(name)
        """
        try Data((contents + "\n").utf8).write(
            to: package.appendingPathComponent("SKILL.md")
        )
    }
}
