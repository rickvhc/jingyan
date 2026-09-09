import AppKit
import SwiftUI

/// A background hit target inside the list, behind rows and away from reader/toolbar controls.
struct JingyanListBackgroundInteraction: NSViewRepresentable {
    let clearSelection: () -> Void

    func makeNSView(context: Context) -> JingyanListBackgroundEventView {
        let view = JingyanListBackgroundEventView()
        view.identifier = NSUserInterfaceItemIdentifier("jingyan.list.background")
        return view
    }

    func updateNSView(_ view: JingyanListBackgroundEventView, context: Context) {
        view.clearSelection = clearSelection
    }

    static func dismantleNSView(_ view: JingyanListBackgroundEventView, coordinator: ()) {
        view.clearSelection = nil
    }
}

final class JingyanListBackgroundEventView: NSView {
    var clearSelection: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard !event.modifierFlags.contains(.control) else { return }
        clearSelection?()
    }
}
