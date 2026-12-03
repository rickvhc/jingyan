import AppKit
import SwiftUI

/// Handles only this row's events; no window-wide or global event monitors.
struct JingyanResourceRowInteraction: NSViewRepresentable {
    let identifier: String
    let exportTitle: String
    let trashTitle: String
    let selectAction: (NSEvent.ModifierFlags) -> Void
    let contextSelectionAction: () -> Void
    let exportAction: () -> Void
    let trashAction: (() -> Void)?

    func makeNSView(context: Context) -> JingyanResourceRowEventView {
        JingyanResourceRowEventView()
    }

    func updateNSView(_ view: JingyanResourceRowEventView, context: Context) {
        view.identifier = NSUserInterfaceItemIdentifier(identifier)
        view.exportTitle = exportTitle
        view.trashTitle = trashTitle
        view.selectAction = selectAction
        view.contextSelectionAction = contextSelectionAction
        view.exportAction = exportAction
        view.trashAction = trashAction
    }

    static func dismantleNSView(_ view: JingyanResourceRowEventView, coordinator: ()) {
        view.selectAction = nil
        view.contextSelectionAction = nil
        view.exportAction = nil
        view.trashAction = nil
    }
}

final class JingyanResourceRowEventView: NSView {
    var exportTitle = ""
    var trashTitle = ""
    var selectAction: ((NSEvent.ModifierFlags) -> Void)?
    var contextSelectionAction: (() -> Void)?
    var exportAction: (() -> Void)?
    var trashAction: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            super.rightMouseDown(with: event)
        } else {
            selectAction?(event.modifierFlags)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard exportAction != nil || trashAction != nil else { return nil }
        contextSelectionAction?()
        let menu = NSMenu()
        menu.autoenablesItems = false
        let export = NSMenuItem(title: exportTitle, action: #selector(exportSelection), keyEquivalent: "")
        export.target = self
        export.image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: nil)
        export.isEnabled = exportAction != nil
        menu.addItem(export)
        menu.addItem(.separator())
        let trash = NSMenuItem(title: trashTitle, action: #selector(requestTrash), keyEquivalent: "")
        trash.target = self
        trash.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)
        trash.isEnabled = trashAction != nil
        menu.addItem(trash)
        return menu
    }

    @objc private func exportSelection() {
        exportAction?()
    }

    @objc private func requestTrash() {
        trashAction?()
    }
}
