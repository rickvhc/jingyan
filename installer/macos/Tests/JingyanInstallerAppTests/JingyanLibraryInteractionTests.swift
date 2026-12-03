import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import JingyanInstallerApp
@testable import JingyanInstallerCore

@MainActor
final class JingyanLibraryInteractionTests: XCTestCase {
    func testNativeTrashMenuAndConfirmationRespectLanguageAndCancel() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let bundle = try XCTUnwrap(Bundle(url: root.appendingPathComponent("Resources")))
        for (language, trashTitle, cancelTitle, multipleTitle) in [
            (JingyanAppLanguage.english, "Move to Trash", "Cancel", "Move 2 resources to Trash?"),
            (.simplifiedChinese, "移到废纸篓", "取消", "将 2 个资源移到废纸篓？"),
        ] {
            let fixture = try LibraryInteractionFixture()
            try fixture.addSkill()
            let trashRoot = fixture.home.appendingPathComponent("test-trash")
            let service = JingyanLibraryService(trashResource: { package in
                try FileManager.default.createDirectory(at: trashRoot, withIntermediateDirectories: true)
                let destination = trashRoot.appendingPathComponent(package.lastPathComponent)
                try FileManager.default.moveItem(at: package, to: destination)
                return destination
            })
            let viewModel = JingyanLibraryViewModel(service: service, home: fixture.home)
            let defaultsName = "jingyan-trash-language-test-\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
            defaults.set(language.rawValue, forKey: JingyanAppLanguage.storageKey)
            defer { defaults.removePersistentDomain(forName: defaultsName) }
            let content = JingyanManagerView(
                viewModel: viewModel, navigation: JingyanManagerNavigation(), localizationBundle: bundle
            ).defaultAppStorage(defaults)
            let window = NSWindow(
                contentRect: NSRect(x: -4_000, y: -4_000, width: 1_200, height: 720),
                styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false
            )
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: content)
            window.orderFront(nil)
            defer {
                if let sheet = window.attachedSheet { window.endSheet(sheet) }
                window.orderOut(nil)
                window.close()
            }
            let host = try XCTUnwrap(window.contentView)
            for _ in 0..<100 where descendants(in: host, of: JingyanResourceRowEventView.self).count < 2 {
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            let row = try XCTUnwrap(descendants(in: host, of: JingyanResourceRowEventView.self).first)
            let menuEvent = try mouseEvent(at: .zero, in: window, type: .rightMouseDown)
            let menu = try XCTUnwrap(row.menu(for: menuEvent))
            let trash = try XCTUnwrap(menu.items.last)
            XCTAssertEqual(trash.title, trashTitle)
            viewModel.selectAllFilteredDocuments()
            XCTAssertEqual(viewModel.selectedDocuments.count, 2)
            XCTAssertNil(viewModel.pendingTrash)

            for confirms in [false, true] {
                XCTAssertTrue(NSApplication.shared.sendAction(
                    try XCTUnwrap(trash.action), to: trash.target, from: trash
                ))
                let sheet = try await attachedSheet(to: window)
                let sheetContent = try XCTUnwrap(sheet.contentView)
                let fields = descendants(in: sheetContent, of: NSTextField.self)
                XCTAssertTrue(fields.contains { $0.stringValue == multipleTitle })
                XCTAssertTrue(fields.contains {
                    $0.stringValue.contains("test-resource") && $0.stringValue.contains("test-skill")
                })
                XCTAssertEqual(viewModel.documents.count, 2, "Nothing moves before confirmation")
                XCTAssertFalse(FileManager.default.fileExists(atPath: trashRoot.path))
                let buttons = descendants(in: sheetContent, of: NSButton.self)
                XCTAssertNotNil(buttons.first { $0.title == trashTitle })
                XCTAssertNotNil(buttons.first { $0.title == cancelTitle })
                let action = try XCTUnwrap(buttons.first {
                    $0.title == (confirms ? trashTitle : cancelTitle)
                })
                action.performClick(nil)
                for _ in 0..<150 where window.attachedSheet != nil {
                    try await Task.sleep(nanoseconds: 20_000_000)
                }
                XCTAssertNil(window.attachedSheet)
                if !confirms {
                    XCTAssertEqual(viewModel.documents.count, 2)
                    XCTAssertNil(viewModel.pendingTrash)
                    XCTAssertFalse(FileManager.default.fileExists(atPath: trashRoot.path))
                }
            }
            for _ in 0..<150 where !viewModel.documents.isEmpty {
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            XCTAssertTrue(viewModel.documents.isEmpty)
            XCTAssertNil(viewModel.errorMessage)
            XCTAssertEqual(
                Set(try FileManager.default.contentsOfDirectory(atPath: trashRoot.path)),
                ["test-resource", "test-skill"]
            )
        }
    }

    func testTrashConfirmationResourcesExistInEverySupportedLanguage() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let bundle = try XCTUnwrap(Bundle(url: root.appendingPathComponent("Resources")))
        for language in [JingyanAppLanguage.english, .simplifiedChinese] {
            for key in ["library.delete", "library.delete.title", "library.delete.multiple.title",
                        "library.delete.selection.message", "common.cancel", "common.error", "common.ok"] {
                XCTAssertNotEqual(language.localized(key, bundle: bundle), key)
            }
        }
    }

    func testTrashConfirmationBoundsLongBatchPreviewsAndLocalizesRemainingCount() async throws {
        let fixture = try LibraryInteractionFixture()
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        await viewModel.refresh()
        let document = try XCTUnwrap(viewModel.documents.first)
        let alert = JingyanLibraryAlert.trash(JingyanTrashRequest(
            documents: Array(repeating: document, count: 20)
        ))
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let bundle = try XCTUnwrap(Bundle(url: root.appendingPathComponent("Resources")))
        for (language, remainder) in [
            (JingyanAppLanguage.english, "12 more resources"), (.simplifiedChinese, "另有 12 个资源"),
        ] {
            let message = alert.message(language: language, bundle: bundle)
            XCTAssertEqual(message.filter { $0 == "•" }.count, 8)
            XCTAssertTrue(message.contains(remainder))
            XCTAssertTrue(alert.title(language: language, bundle: bundle).contains("20"))
        }
    }

    func testClickingListWhitespaceClearsSelectionButRowsStillSelect() async throws {
        let fixture = try LibraryInteractionFixture()
        let viewModel = JingyanLibraryViewModel(home: fixture.home)
        let window = NSWindow(
            contentRect: NSRect(x: -4_000, y: -4_000, width: 1_200, height: 720),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: JingyanManagerView(viewModel: viewModel))
        window.orderFront(nil)
        defer {
            window.orderOut(nil)
            window.close()
        }
        let content = try XCTUnwrap(window.contentView)
        for _ in 0..<100 where descendants(in: content, of: JingyanResourceRowEventView.self).isEmpty {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let row = try XCTUnwrap(descendants(in: content, of: JingyanResourceRowEventView.self).first)
        let rowFrame = row.convert(row.bounds, to: content)
        let pointInContent = NSPoint(
            x: rowFrame.midX,
            y: content.isFlipped ? rowFrame.maxY + 40 : rowFrame.minY - 40
        )
        let hit = try XCTUnwrap(content.hitTest(content.convert(pointInContent, to: content.superview)))
        XCTAssertFalse(hit is JingyanResourceRowEventView)
        XCTAssertFalse(viewModel.selectedDocumentIDs.isEmpty)
        XCTAssertEqual(hit.identifier?.rawValue, "jingyan.list.background")
        guard hit.identifier?.rawValue == "jingyan.list.background" else { return }

        let click = try mouseEvent(at: content.convert(pointInContent, to: nil), in: window)
        hit.mouseDown(with: click)
        hit.mouseUp(with: try mouseEvent(at: click.locationInWindow, in: window, type: .leftMouseUp))
        try await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertTrue(viewModel.selectedDocumentIDs.isEmpty)
        XCTAssertNil(viewModel.selectedDocument)
        row.mouseDown(with: click)
        XCTAssertEqual(viewModel.selectedDocumentIDs, [try XCTUnwrap(row.identifier?.rawValue)])

        viewModel.searchText = "no-matching-resource"
        for _ in 0..<100 where !descendants(in: content, of: JingyanResourceRowEventView.self).isEmpty {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let emptyHit = try XCTUnwrap(content.hitTest(content.convert(pointInContent, to: content.superview)))
        XCTAssertEqual(emptyHit.identifier?.rawValue, "jingyan.list.background")
        guard emptyHit.identifier?.rawValue == "jingyan.list.background" else { return }
        emptyHit.mouseDown(with: click)
        viewModel.searchText = ""
        XCTAssertTrue(viewModel.selectedDocumentIDs.isEmpty)
        XCTAssertNil(viewModel.selectedDocumentID)
    }

    private func descendants<T: NSView>(in view: NSView, of type: T.Type) -> [T] {
        (view as? T).map { [$0] } ?? view.subviews.flatMap { descendants(in: $0, of: type) }
    }

    private func attachedSheet(to window: NSWindow) async throws -> NSWindow {
        for _ in 0..<150 {
            if let sheet = window.attachedSheet { return sheet }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        return try XCTUnwrap(window.attachedSheet)
    }

    private func mouseEvent(
        at point: NSPoint,
        in window: NSWindow,
        type: NSEvent.EventType = .leftMouseDown
    ) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
    }
}

private final class LibraryInteractionFixture {
    let home: URL

    init() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent(
            "jingyan-library-interaction-\(UUID().uuidString)", isDirectory: true
        )
        let package = home.appendingPathComponent(".jingyan/.library/test-resource", isDirectory: true)
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".jingyan/.library/.git"),
                                                withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        try Data("""
        ---
        id: test-resource
        title: Test resource
        kind: solution
        ---

        Test content.
        """.utf8).write(to: package.appendingPathComponent("JINGYAN.md"))
    }

    deinit {
        try? FileManager.default.removeItem(at: home)
    }

    func addSkill() throws {
        let package = home.appendingPathComponent(".jingyan/.library/test-skill", isDirectory: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        try Data("""
        ---
        name: test-skill
        description: Use when testing resource selection.
        ---

        Skill contents.
        """.utf8).write(to: package.appendingPathComponent("SKILL.md"))
    }
}
