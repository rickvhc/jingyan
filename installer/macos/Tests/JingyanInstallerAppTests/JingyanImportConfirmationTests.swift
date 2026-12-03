import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import JingyanInstallerApp
@testable import JingyanInstallerCore

@MainActor
final class JingyanImportConfirmationTests: XCTestCase {
    func testRepeatedIdenticalImportCreatesNewConfirmationIdentity() async throws {
        let fixture = try ImportConfirmationFixture()
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        let source = try XCTUnwrap(viewModel.preferredImportSource)
        _ = try fixture.package(name: "resource", root: source.root, body: "original")
        _ = try fixture.package(name: "resource", root: fixture.incoming, body: "incoming")
        let archive = try fixture.archive()
        assertFalse(await viewModel.importArchive(from: archive, to: source))
        let first = try XCTUnwrap(viewModel.pendingImportReplacement)
        assertFalse(await viewModel.importArchive(from: archive, to: source))
        let second = try XCTUnwrap(viewModel.pendingImportReplacement)
        XCTAssertNotEqual(first, second)
        assertFalse(await viewModel.confirmImportReplacement(first))
        XCTAssertEqual(viewModel.pendingImportReplacement, second)
    }
    func testImportSheetUsesOneNeutralSurfaceInLightAndDarkAppearance() async throws {
        let fixture = try ImportConfirmationFixture()
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        let defaultsName = "jingyan-import-appearance-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
        defaults.set(JingyanAppLanguage.simplifiedChinese.rawValue, forKey: JingyanAppLanguage.storageKey)
        defer { defaults.removePersistentDomain(forName: defaultsName) }

        for (appearance, colorScheme, snapshotKey) in [
            (NSAppearance.Name.aqua, ColorScheme.light, "JINGYAN_IMPORT_LIGHT_SNAPSHOT_PATH"),
            (.darkAqua, .dark, "JINGYAN_IMPORT_DARK_SNAPSHOT_PATH"),
        ] {
            let content = ImportResourceSheet(
                viewModel: viewModel,
                archiveURL: fixture.incoming.appendingPathComponent("Jingyan.zip"),
                onImported: {},
                localizationBundle: try resourcesBundle()
            )
            .defaultAppStorage(defaults)
            .environment(\.colorScheme, colorScheme)
            let host = NSHostingView(rootView: content)
            let window = NSWindow(
                contentRect: NSRect(x: -4_000, y: -4_000, width: 500, height: 400),
                styleMask: [.titled, .closable], backing: .buffered, defer: false
            )
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: appearance)
            window.contentView = host
            window.setContentSize(host.fittingSize)
            window.orderFront(nil)
            defer {
                window.orderOut(nil)
                window.close()
            }
            try await Task.sleep(nanoseconds: 100_000_000)
            host.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            if let path = ProcessInfo.processInfo.environment[snapshotKey] {
                try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                    .write(to: URL(fileURLWithPath: path))
            }

            // Sample unused perimeter on each side, including the former glass-container edge.
            let points = [
                NSPoint(x: 12, y: 12),
                NSPoint(x: host.bounds.width - 12, y: 12),
                NSPoint(x: 12, y: host.bounds.height / 2),
                NSPoint(x: 22, y: host.bounds.height / 2),
                NSPoint(x: host.bounds.width - 12, y: host.bounds.height / 2),
                NSPoint(x: 12, y: host.bounds.height - 12),
            ]
            let colors = try points.map { point in
                let x = Int(point.x * CGFloat(bitmap.pixelsWide) / host.bounds.width)
                let y = Int(point.y * CGFloat(bitmap.pixelsHigh) / host.bounds.height)
                return try XCTUnwrap(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
            }
            let reference = try XCTUnwrap(colors.first)
            for color in colors {
                XCTAssertEqual(color.alphaComponent, 1, accuracy: 0.01)
                XCTAssertEqual(color.redComponent, color.greenComponent, accuracy: 0.01)
                XCTAssertEqual(color.greenComponent, color.blueComponent, accuracy: 0.01)
                XCTAssertEqual(color.redComponent, reference.redComponent, accuracy: 0.01)
            }
            if colorScheme == .light {
                XCTAssertGreaterThan(reference.redComponent, 0.8)
            } else {
                XCTAssertLessThan(reference.redComponent, 0.3)
            }
        }
    }

    func testNativeReplacementAlertCancelsAndReconfirmsChangedFiles() async throws {
        for (language, cancelTitle, replaceTitle, alertTitle) in [
            (JingyanAppLanguage.english, "Cancel", "Replace", "Replace Existing Packages?"),
            (.simplifiedChinese, "取消", "替换", "替换已有资源包？"),
        ] {
            let fixture = try ImportConfirmationFixture()
            let viewModel = JingyanLibraryViewModel(home: fixture.home)
            await viewModel.refresh()
            let source = try XCTUnwrap(viewModel.preferredImportSource)
            let original = try fixture.package(name: "resource", root: source.root, body: "original")
            _ = try fixture.package(name: "resource", root: fixture.incoming, body: "incoming")
            let archive = try fixture.archive()
            let defaultsName = "jingyan-native-import-test-\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
            defaults.set(language.rawValue, forKey: JingyanAppLanguage.storageKey)
            defer { defaults.removePersistentDomain(forName: defaultsName) }
            var importedCount = 0
            let content = ImportResourceSheet(
                viewModel: viewModel,
                archiveURL: archive,
                onImported: { importedCount += 1 },
                localizationBundle: try resourcesBundle()
            ).defaultAppStorage(defaults)
            let window = NSWindow(
                contentRect: NSRect(x: -4_000, y: -4_000, width: 540, height: 420),
                styleMask: [.titled, .closable], backing: .buffered, defer: false
            )
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: content)
            window.orderFront(nil)
            defer {
                if let sheet = window.attachedSheet {
                    window.endSheet(sheet)
                }
                window.orderOut(nil)
                window.close()
            }
            try await Task.sleep(nanoseconds: 100_000_000)

            assertFalse(await viewModel.importArchive(from: archive, to: source))
            let initialSheet = try await alertSheet(for: window)
            let initialView = try XCTUnwrap(initialSheet.contentView)
            XCTAssertTrue(textFields(in: initialView).contains { $0.stringValue == alertTitle })
            let replacementExplanation = language == .english ? "entire folder" : "整个文件夹"
            XCTAssertTrue(textFields(in: initialView).contains {
                $0.stringValue.contains(replacementExplanation) && $0.stringValue.contains("resource")
            })
            let cancel = try XCTUnwrap(buttons(in: initialView).first { $0.title == cancelTitle })
            XCTAssertNotNil(buttons(in: initialView).first { $0.title == replaceTitle })
            cancel.performClick(nil)
            try await waitForSheetDismissal(from: window)
            XCTAssertNil(viewModel.pendingImportReplacement)
            XCTAssertEqual(try fixture.attachment(in: original), "original")
            XCTAssertEqual(importedCount, 0)

            assertFalse(await viewModel.importArchive(from: archive, to: source))
            let secondSheet = try await alertSheet(for: window)
            let secondView = try XCTUnwrap(secondSheet.contentView)
            let replace = try XCTUnwrap(buttons(in: secondView).first { $0.title == replaceTitle })
            let priorRequest = try XCTUnwrap(viewModel.pendingImportReplacement)
            try Data("changed while presented".utf8).write(
                to: original.appendingPathComponent("attachment.txt")
            )
            replace.performClick(nil)
            let refreshedSheet = try await alertSheet(for: window, excluding: secondSheet)
            XCTAssertNotEqual(viewModel.pendingImportReplacement?.conflicts, priorRequest.conflicts)
            XCTAssertEqual(try fixture.attachment(in: original), "changed while presented")
            XCTAssertEqual(importedCount, 0)
            let refreshedView = try XCTUnwrap(refreshedSheet.contentView)
            let confirmedReplace = try XCTUnwrap(buttons(in: refreshedView).first {
                $0.title == replaceTitle
            })
            confirmedReplace.performClick(nil)
            try await waitForSheetDismissal(from: window)
            for _ in 0..<150 where importedCount == 0 {
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            XCTAssertEqual(try fixture.attachment(in: original), "incoming")
            XCTAssertEqual(importedCount, 1)
            XCTAssertNil(viewModel.pendingImportReplacement)

            try Data("broken archive".utf8).write(to: archive)
            assertFalse(await viewModel.importArchive(from: archive, to: source))
            let errorSheet = try await alertSheet(for: window)
            let errorView = try XCTUnwrap(errorSheet.contentView)
            let bundle = try resourcesBundle()
            let errorTitle = language.localized("common.error", bundle: bundle)
            XCTAssertTrue(textFields(in: errorView).contains { $0.stringValue == errorTitle })
            let errorExplanation = language == .english ? "could not be imported" : "未能导入"
            XCTAssertTrue(textFields(in: errorView).contains { $0.stringValue.contains(errorExplanation) })
            let okTitle = language.localized("common.ok", bundle: bundle)
            let acknowledge = try XCTUnwrap(buttons(in: errorView).first { $0.title == okTitle })
            acknowledge.performClick(nil)
            try await waitForSheetDismissal(from: window)
            XCTAssertNil(viewModel.errorMessage)
            XCTAssertTrue(window.isVisible, "An import error must leave the source picker open")
            XCTAssertEqual(
                importedCount, 1, "An import error must not invoke the successful import callback"
            )
            XCTAssertEqual(try fixture.attachment(in: original), "incoming")
        }
    }

    func testDuplicateArchiveWaitsForConfirmationWithoutReportingAGenericError() async throws {
        let fixture = try ImportConfirmationFixture()
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        let source = try XCTUnwrap(viewModel.preferredImportSource)
        let original = try fixture.package(name: "same-name", root: source.root, body: "original")
        _ = try fixture.package(name: "same-name", root: fixture.incoming, body: "incoming")
        let archive = try fixture.archive()
        await viewModel.refresh()

        assertFalse(await viewModel.importArchive(from: archive, to: source))

        XCTAssertNil(viewModel.errorMessage, "Duplicate names must use a confirmation, not a core error")
        XCTAssertEqual(try fixture.attachment(in: original), "original")
        XCTAssertEqual(viewModel.documents.map(\.title), ["same-name original"])
        let request = try XCTUnwrap(viewModel.pendingImportReplacement)
        XCTAssertEqual(request.archiveURL, archive)
        XCTAssertEqual(request.source, source)
        XCTAssertEqual(request.conflicts.map(\.packageName), ["same-name"])
    }

    func testCancelMixedBatchDoesNotWriteAnyPackageOrClearTheCurrentSelection() async throws {
        let fixture = try ImportConfirmationFixture()
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        let source = try XCTUnwrap(viewModel.preferredImportSource)
        for (name, type) in [("jingyan", JingyanResourceType.jingyan), ("skill", .skill)] {
            _ = try fixture.package(name: name, root: source.root, body: "original", resourceType: type)
            _ = try fixture.package(
                name: name, root: fixture.incoming, body: "incoming", resourceType: type
            )
        }
        _ = try fixture.package(name: "new-package", root: fixture.incoming, body: "incoming")
        let archive = try fixture.archive()
        await viewModel.refresh()
        let selectedIDs = viewModel.selectedDocumentIDs

        assertFalse(await viewModel.importArchive(from: archive, to: source))
        XCTAssertEqual(
            viewModel.pendingImportReplacement?.conflicts.map(\.packageName),
            ["jingyan", "skill"]
        )
        viewModel.cancelImportReplacement()

        XCTAssertNil(viewModel.pendingImportReplacement)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.selectedDocumentIDs, selectedIDs)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: source.root.appendingPathComponent("new-package").path
        ))
        for name in ["jingyan", "skill"] {
            XCTAssertEqual(try fixture.attachment(in: source.root.appendingPathComponent(name)), "original")
        }
        assertFalse(await viewModel.importArchive(from: archive, to: source))
        XCTAssertNotNil(viewModel.pendingImportReplacement, "Cancel must not approve the next import")
    }

    func testCapturedConfirmationReplacesWholeMixedBatchAfterPresentationBindingIsCleared() async throws {
        let fixture = try ImportConfirmationFixture()
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        let source = try XCTUnwrap(viewModel.preferredImportSource)
        for (name, type) in [("jingyan", JingyanResourceType.jingyan), ("skill", .skill)] {
            let original = try fixture.package(
                name: name, root: source.root, body: "original", resourceType: type
            )
            try Data("old only".utf8).write(to: original.appendingPathComponent("old-only.txt"))
            _ = try fixture.package(
                name: name, root: fixture.incoming, body: "incoming", resourceType: type
            )
        }
        _ = try fixture.package(name: "new-package", root: fixture.incoming, body: "incoming")
        let archive = try fixture.archive()
        assertFalse(await viewModel.importArchive(from: archive, to: source))
        let request = try XCTUnwrap(viewModel.pendingImportReplacement)

        // SwiftUI can clear presentation state before it invokes the captured button action.
        viewModel.dismissImportReplacement()
        viewModel.clearError()
        assertTrue(await viewModel.confirmImportReplacement(request))

        XCTAssertNil(viewModel.pendingImportReplacement)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.selectedFilterID, source.id)
        XCTAssertEqual(
            Set(viewModel.selectedDocuments.map(\.packageName)),
            ["jingyan", "skill", "new-package"]
        )
        for document in viewModel.documents {
            XCTAssertEqual(try fixture.attachment(in: document.packageURL), "incoming")
            XCTAssertFalse(FileManager.default.fileExists(
                atPath: document.packageURL.appendingPathComponent("old-only.txt").path
            ))
        }
    }

    func testChangedExistingFilesRequestFreshConfirmationInsteadOfReusingOldApproval() async throws {
        let fixture = try ImportConfirmationFixture()
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        let source = try XCTUnwrap(viewModel.preferredImportSource)
        let original = try fixture.package(name: "resource", root: source.root, body: "original")
        _ = try fixture.package(name: "resource", root: fixture.incoming, body: "incoming")
        assertFalse(await viewModel.importArchive(from: try fixture.archive(), to: source))
        let request = try XCTUnwrap(viewModel.pendingImportReplacement)
        try Data("changed after prompt".utf8).write(to: original.appendingPathComponent("attachment.txt"))
        viewModel.dismissImportReplacement()

        assertFalse(await viewModel.confirmImportReplacement(request))

        let refreshed = try XCTUnwrap(viewModel.pendingImportReplacement)
        XCTAssertNotEqual(refreshed.conflicts, request.conflicts)
        XCTAssertEqual(refreshed.archiveURL, request.archiveURL)
        XCTAssertEqual(refreshed.source, request.source)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(try fixture.attachment(in: original), "changed after prompt")
        assertTrue(await viewModel.confirmImportReplacement(refreshed))
        XCTAssertEqual(try fixture.attachment(in: original), "incoming")
    }

    func testChangedArchiveRequestsFreshConfirmationBeforeReplacing() async throws {
        let fixture = try ImportConfirmationFixture()
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        let source = try XCTUnwrap(viewModel.preferredImportSource)
        let original = try fixture.package(name: "resource", root: source.root, body: "original")
        let incoming = try fixture.package(name: "resource", root: fixture.incoming, body: "incoming")
        let archive = try fixture.archive()
        assertFalse(await viewModel.importArchive(from: archive, to: source))
        let request = try XCTUnwrap(viewModel.pendingImportReplacement)
        try Data("changed ZIP".utf8).write(to: incoming.appendingPathComponent("attachment.txt"))
        try FileManager.default.removeItem(at: archive)
        try ZipArchiveTool.create(fromContentsOf: fixture.incoming, at: archive)

        assertFalse(await viewModel.confirmImportReplacement(request))

        let refreshed = try XCTUnwrap(viewModel.pendingImportReplacement)
        XCTAssertNotEqual(refreshed.conflicts, request.conflicts)
        XCTAssertEqual(try fixture.attachment(in: original), "original")
        XCTAssertNil(viewModel.errorMessage)
        assertTrue(await viewModel.confirmImportReplacement(refreshed))
        XCTAssertEqual(try fixture.attachment(in: original), "changed ZIP")
    }

    func testNewImportAttemptInvalidatesPreviousSourceConfirmation() async throws {
        let fixture = try ImportConfirmationFixture()
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        let source = try XCTUnwrap(viewModel.preferredImportSource)
        let otherHome = fixture.temporary.appendingPathComponent("other-home")
        let original = try fixture.package(name: "resource", root: source.root, body: "original")
        let otherOriginal = try fixture.package(name: "resource", root: otherHome.appendingPathComponent(".jingyan"),
                                                body: "other")
        let otherSource = try XCTUnwrap(JingyanLibraryService().snapshot(home: otherHome).sources.first)
        _ = try fixture.package(name: "resource", root: fixture.incoming, body: "incoming")
        let archive = try fixture.archive()
        assertFalse(await viewModel.importArchive(from: archive, to: source))
        let request = try XCTUnwrap(viewModel.pendingImportReplacement)
        assertFalse(await viewModel.importArchive(from: archive, to: otherSource))

        assertFalse(await viewModel.confirmImportReplacement(request))

        XCTAssertEqual(try fixture.attachment(in: original), "original")
        XCTAssertEqual(try fixture.attachment(in: otherOriginal), "other")
    }

    func testGenericImportErrorReplacesPendingConfirmationWithoutWriting() async throws {
        let fixture = try ImportConfirmationFixture()
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        let source = try XCTUnwrap(viewModel.preferredImportSource)
        let original = try fixture.package(name: "resource", root: source.root, body: "original")
        _ = try fixture.package(name: "resource", root: fixture.incoming, body: "incoming")
        let archive = try fixture.archive()
        assertFalse(await viewModel.importArchive(from: archive, to: source))
        let request = try XCTUnwrap(viewModel.pendingImportReplacement)
        try Data("broken archive".utf8).write(to: archive)

        assertFalse(await viewModel.confirmImportReplacement(request))

        XCTAssertNil(viewModel.pendingImportReplacement)
        XCTAssertNotNil(viewModel.errorMessage)
        XCTAssertEqual(try fixture.attachment(in: original), "original")
        viewModel.clearError()
        XCTAssertNil(viewModel.errorMessage)
    }

    func testReplacementCopyExistsInActualEnglishAndChineseResources() async throws {
        let bundle = try resourcesBundle()
        let keys = [
            "library.import.replace.title",
            "library.import.replace.message",
            "library.import.replace.action",
            "library.import.error.message",
            "common.cancel",
            "common.error",
            "common.ok",
            "library.import.title",
            "library.import.subtitle",
            "library.import.archive",
            "library.import.location",
            "library.import.action",
        ]

        for language in [JingyanAppLanguage.english, .simplifiedChinese] {
            for key in keys {
                let translated = language.localized(key, bundle: bundle)
                XCTAssertNotEqual(translated, key, "Missing \(language.rawValue) translation: \(key)")
                XCTAssertFalse(translated.isEmpty)
            }
        }
        XCTAssertEqual(JingyanAppLanguage.english.localized("common.cancel", bundle: bundle), "Cancel")
        XCTAssertEqual(
            JingyanAppLanguage.simplifiedChinese.localized("common.cancel", bundle: bundle), "取消"
        )
    }

    func testAlertMessagesUseActualConfiguredLanguageAndWholeFolderReplacementCopy() async throws {
        let fixture = try ImportConfirmationFixture()
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        let source = try XCTUnwrap(viewModel.preferredImportSource)
        for name in ["first-package", "second-package"] {
            _ = try fixture.package(name: name, root: source.root, body: "original")
            _ = try fixture.package(name: name, root: fixture.incoming, body: "incoming")
        }
        assertFalse(await viewModel.importArchive(from: try fixture.archive(), to: source))
        let alert = JingyanImportAlert.replacement(try XCTUnwrap(viewModel.pendingImportReplacement))
        let bundle = try resourcesBundle()
        let english = alert.message(language: .english, bundle: bundle)
        let chinese = alert.message(language: .simplifiedChinese, bundle: bundle)

        XCTAssertEqual(alert.title(language: .english, bundle: bundle), "Replace Existing Packages?")
        XCTAssertEqual(
            alert.title(language: .simplifiedChinese, bundle: bundle), "替换已有资源包？"
        )
        XCTAssertEqual(
            JingyanAppLanguage.english.localized("library.import.replace.action", bundle: bundle), "Replace"
        )
        XCTAssertEqual(
            JingyanAppLanguage.simplifiedChinese.localized("library.import.replace.action", bundle: bundle),
            "替换"
        )
        XCTAssertTrue(english.contains("entire folder"))
        XCTAssertTrue(english.contains("attachments"))
        XCTAssertTrue(chinese.contains("整个文件夹"))
        XCTAssertTrue(chinese.contains("附件"))
        for message in [english, chinese] {
            XCTAssertTrue(message.contains("first-package"))
            XCTAssertTrue(message.contains("second-package"))
            XCTAssertFalse(message.contains("%@"))
            XCTAssertFalse(message.contains("Import requires replacement confirmation"))
        }
        let error = JingyanImportAlert.failure("Test diagnostic")
        XCTAssertTrue(error.message(language: .english, bundle: bundle).contains("could not be imported"))
        XCTAssertTrue(error.message(language: .simplifiedChinese, bundle: bundle).contains("未能导入"))
        XCTAssertTrue(error.message(language: .english, bundle: bundle).contains("Test diagnostic"))
    }

    func testSystemLanguageAndExplicitOverrideResolveActualReplacementResources() async throws {
        let bundle = try resourcesBundle()
        let keys = [
            "library.import.replace.title", "library.import.replace.message",
            "library.import.replace.action", "common.cancel", "library.import.error.message",
        ]
        for (preference, expected) in [("zh-Hant-TW", "zh-Hans"), ("en-US", "en"), ("fr-FR", "en")] {
            let resolved = JingyanAppLanguage.system.localizationIdentifier(
                preferredLanguages: [preference]
            )
            XCTAssertEqual(resolved, expected)
            let language = try XCTUnwrap(JingyanAppLanguage(rawValue: resolved))
            let expectedBundle = try XCTUnwrap(Bundle(
                url: bundle.bundleURL.appendingPathComponent("\(expected).lproj")
            ))
            for key in keys {
                XCTAssertEqual(
                    language.localized(key, bundle: bundle),
                    expectedBundle.localizedString(forKey: key, value: nil, table: nil)
                )
            }
        }
        XCTAssertEqual(
            JingyanAppLanguage.english.localizationIdentifier(preferredLanguages: ["zh-Hans"]), "en"
        )
        let systemLanguage = try XCTUnwrap(JingyanAppLanguage(
            rawValue: JingyanAppLanguage.system.localizationIdentifier()
        ))
        for key in keys {
            XCTAssertEqual(
                JingyanAppLanguage.system.localized(key, bundle: bundle),
                systemLanguage.localized(key, bundle: bundle)
            )
        }
    }

    private func resourcesBundle() throws -> Bundle {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try XCTUnwrap(Bundle(url: packageRoot.appendingPathComponent("Resources")))
    }

    private func alertSheet(
        for window: NSWindow,
        excluding previous: NSWindow? = nil
    ) async throws -> NSWindow {
        for _ in 0..<150 {
            if let sheet = window.attachedSheet, sheet !== previous {
                return sheet
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        return try XCTUnwrap(window.attachedSheet.flatMap { $0 === previous ? nil : $0 })
    }

    private func waitForSheetDismissal(from window: NSWindow) async throws {
        for _ in 0..<150 {
            if window.attachedSheet == nil {
                return
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertNil(window.attachedSheet)
    }

    private func buttons(in view: NSView) -> [NSButton] {
        (view as? NSButton).map { [$0] } ?? view.subviews.flatMap { buttons(in: $0) }
    }

    private func textFields(in view: NSView) -> [NSTextField] {
        (view as? NSTextField).map { [$0] } ?? view.subviews.flatMap { textFields(in: $0) }
    }
}

private final class ImportConfirmationFixture {
    let temporary: URL
    let home: URL
    let incoming: URL

    init() throws {
        temporary = FileManager.default.temporaryDirectory.appendingPathComponent(
            "jingyan-import-confirmation-test-\(UUID().uuidString)",
            isDirectory: true
        )
        home = temporary.appendingPathComponent("home", isDirectory: true)
        incoming = temporary.appendingPathComponent("incoming", isDirectory: true)
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".jingyan/.library/.git"),
                                                withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: temporary)
    }

    func package(
        name: String,
        root: URL,
        body: String,
        resourceType: JingyanResourceType = .jingyan
    ) throws -> URL {
        let package = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        let metadata = resourceType == .jingyan
            ? "id: \(name)\ntitle: \(name) \(body)\nkind: solution"
            : "name: \(name)\ndescription: Test import confirmation"
        let manifestName = resourceType == .jingyan ? "JINGYAN.md" : "SKILL.md"
        try Data("---\n\(metadata)\n---\n\n\(body)\n".utf8).write(
            to: package.appendingPathComponent(manifestName)
        )
        try Data(body.utf8).write(to: package.appendingPathComponent("attachment.txt"))
        return package
    }

    func archive() throws -> URL {
        let archive = temporary.appendingPathComponent("incoming-\(UUID().uuidString).zip")
        try ZipArchiveTool.create(fromContentsOf: incoming, at: archive)
        return archive
    }

    func attachment(in package: URL) throws -> String {
        try String(contentsOf: package.appendingPathComponent("attachment.txt"), encoding: .utf8)
    }
}
