import AppKit
import XCTest
@testable import JingyanInstallerApp

@MainActor
final class JingyanResourceRowInteractionTests: XCTestCase {
    func testMouseSelectionUsesTheClickedEventsModifiers() throws {
        let view = JingyanResourceRowEventView()
        var received: [NSEvent.ModifierFlags] = []
        view.selectAction = { received.append($0) }

        for modifiers: NSEvent.ModifierFlags in [[], .command, .shift, [.command, .shift]] {
            view.mouseDown(with: try event(type: .leftMouseDown, modifiers: modifiers))
        }

        XCTAssertEqual(received, [[], .command, .shift, [.command, .shift]])
    }

    func testContextMenuPreparesSelectionBeforeRunningExport() throws {
        let view = JingyanResourceRowEventView()
        var actions: [String] = []
        view.contextSelectionAction = { actions.append("select") }
        view.exportAction = { actions.append("export") }
        view.exportTitle = "导出"

        let menu = try XCTUnwrap(view.menu(for: event(type: .rightMouseDown)))
        XCTAssertEqual(actions, ["select"])
        let item = try XCTUnwrap(menu.items.first)
        XCTAssertEqual(item.title, "导出")
        XCTAssertTrue(NSApplication.shared.sendAction(
            try XCTUnwrap(item.action), to: item.target, from: item
        ))
        XCTAssertEqual(actions, ["select", "export"])

        view.exportTitle = "Export"
        XCTAssertEqual(try view.menu(for: event(type: .rightMouseDown))?.items.first?.title, "Export")
    }

    func testContextMenuIncludesTrashAfterExport() throws {
        let view = JingyanResourceRowEventView()
        view.exportAction = {}
        view.exportTitle = "Export"
        view.trashTitle = "Move to Trash"
        var requested = 0
        view.trashAction = { requested += 1 }

        let menu = try XCTUnwrap(view.menu(for: event(type: .rightMouseDown)))

        XCTAssertEqual(menu.items.filter { !$0.isSeparatorItem }.count, 2)
        let trash = try XCTUnwrap(menu.items.last)
        XCTAssertEqual(trash.title, "Move to Trash")
        XCTAssertNotNil(trash.image)
        XCTAssertEqual(requested, 0, "Opening the menu must not request deletion")
        XCTAssertTrue(NSApplication.shared.sendAction(
            try XCTUnwrap(trash.action), to: trash.target, from: trash
        ))
        XCTAssertEqual(requested, 1)
    }

    private func event(
        type: NSEvent.EventType,
        modifiers: NSEvent.ModifierFlags = []
    ) throws -> NSEvent {
        // Direct responder calls only: never post modifier events to the user's desktop.
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))
    }
}
