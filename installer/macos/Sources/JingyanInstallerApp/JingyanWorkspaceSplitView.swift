import AppKit
import SwiftUI

enum JingyanThreeColumnLayout {
    static let middleMinWidth: CGFloat = 280
    static let middleIdealWidth: CGFloat = 340
    static let middleMaxWidth: CGFloat = 430
    static let detailMinWidth: CGFloat = 360
}

enum JingyanWorkspaceColumn {
    case middle
    case detail
}

enum JingyanWorkspaceTitlebarLayout {
    static let height: CGFloat = 52
    static let horizontalPadding: CGFloat = 16

    static func frame(
        frameViewBounds: CGRect,
        titlebarCenterY: CGFloat
    ) -> CGRect {
        CGRect(
            x: frameViewBounds.minX,
            y: titlebarCenterY - height / 2,
            width: frameViewBounds.width,
            height: height
        )
    }

    static func labelFrame(
        paneFrame: CGRect,
        titlebarFrame: CGRect,
        minimumX: CGFloat = -.greatestFiniteMagnitude,
        maximumX: CGFloat = .greatestFiniteMagnitude
    ) -> CGRect {
        let leading = max(paneFrame.minX + horizontalPadding, minimumX)
        let trailing = min(paneFrame.maxX - horizontalPadding, maximumX)
        return CGRect(
            x: leading - titlebarFrame.minX,
            y: 0,
            width: max(trailing - leading, 0),
            height: titlebarFrame.height
        )
    }

    static func minimumLabelX(
        paneFrame: CGRect,
        controlFrames: [CGRect],
        spacing: CGFloat = 12
    ) -> CGFloat {
        let trailingControlX = controlFrames
            .filter {
                horizontallyIntersects($0, paneFrame)
                    && $0.midX <= paneFrame.midX
            }
            .map(\.maxX)
            .max()
        return max(
            paneFrame.minX + horizontalPadding,
            trailingControlX.map { $0 + spacing } ?? paneFrame.minX
        )
    }

    static func maximumLabelX(
        paneFrame: CGRect,
        controlFrames: [CGRect],
        spacing: CGFloat = 12
    ) -> CGFloat {
        let leadingControlX = controlFrames
            .filter {
                horizontallyIntersects($0, paneFrame)
                    && $0.midX > paneFrame.midX
            }
            .map(\.minX)
            .min()
        return min(
            paneFrame.maxX - horizontalPadding,
            leadingControlX.map { $0 - spacing } ?? paneFrame.maxX
        )
    }

    private static func horizontallyIntersects(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        lhs.maxX > rhs.minX && lhs.minX < rhs.maxX
    }
}

@MainActor
private protocol JingyanWorkspaceTitlebarLayoutInvalidating: AnyObject {
    func scheduleTitlebarLayout()
}

@MainActor
final class JingyanWorkspaceTitlebarCoordinator: ObservableObject {
    private weak var owner: (any JingyanWorkspaceTitlebarLayoutInvalidating)?
    private weak var trackedWindow: NSWindow?
    private var middleFrame: CGRect?
    private var detailFrame: CGRect?

    fileprivate func attach(_ owner: any JingyanWorkspaceTitlebarLayoutInvalidating) {
        self.owner = owner
    }

    fileprivate func detach(_ owner: any JingyanWorkspaceTitlebarLayoutInvalidating) {
        guard self.owner === owner else { return }
        self.owner = nil
    }

    fileprivate func update(
        column: JingyanWorkspaceColumn,
        frame: CGRect,
        window: NSWindow
    ) {
        if trackedWindow !== window {
            trackedWindow = window
            middleFrame = nil
            detailFrame = nil
        }

        let previousFrame: CGRect?
        switch column {
        case .middle:
            previousFrame = middleFrame
            middleFrame = frame
        case .detail:
            previousFrame = detailFrame
            detailFrame = frame
        }
        guard previousFrame != frame else { return }
        owner?.scheduleTitlebarLayout()
    }

    fileprivate func frames(
        in window: NSWindow
    ) -> (middle: CGRect, detail: CGRect)? {
        guard trackedWindow === window,
              let middleFrame,
              let detailFrame,
              middleFrame.width > 1,
              detailFrame.width > 1 else {
            return nil
        }
        return (middle: middleFrame, detail: detailFrame)
    }
}

struct JingyanWorkspaceColumnFrameTracker: NSViewRepresentable {
    let column: JingyanWorkspaceColumn
    let coordinator: JingyanWorkspaceTitlebarCoordinator

    func makeNSView(context: Context) -> TrackingView {
        TrackingView(column: column, coordinator: coordinator)
    }

    func updateNSView(_ nsView: TrackingView, context: Context) {
        nsView.configure(column: column, coordinator: coordinator)
    }

    static func dismantleNSView(_ nsView: TrackingView, coordinator: ()) {
        nsView.deactivate()
    }

    final class TrackingView: NSView {
        private var column: JingyanWorkspaceColumn
        private var coordinator: JingyanWorkspaceTitlebarCoordinator
        private weak var observedWindow: NSWindow?
        private var observationTokens: [NSObjectProtocol] = []
        private var layoutPending = false
        private var dismantled = false
        private var layoutGeneration = 0

        init(
            column: JingyanWorkspaceColumn,
            coordinator: JingyanWorkspaceTitlebarCoordinator
        ) {
            self.column = column
            self.coordinator = coordinator
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override var isOpaque: Bool { false }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard !dismantled, window != nil else { return }
            updateWindowObserversIfNeeded()
            scheduleLayout()
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil {
                detachFromWindow()
            }
            super.viewWillMove(toWindow: newWindow)
        }

        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            scheduleLayout()
        }

        override func setFrameOrigin(_ newOrigin: NSPoint) {
            super.setFrameOrigin(newOrigin)
            scheduleLayout()
        }

        override func layout() {
            super.layout()
            scheduleLayout()
        }

        func configure(
            column: JingyanWorkspaceColumn,
            coordinator: JingyanWorkspaceTitlebarCoordinator
        ) {
            guard !dismantled else { return }
            self.column = column
            self.coordinator = coordinator
            updateWindowObserversIfNeeded()
            scheduleLayout()
        }

        func deactivate() {
            guard !dismantled else { return }
            dismantled = true
            detachFromWindow()
        }

        private func detachFromWindow() {
            layoutGeneration += 1
            layoutPending = false
            observationTokens.forEach(NotificationCenter.default.removeObserver)
            observationTokens.removeAll()
            observedWindow = nil
        }

        private func updateWindowObserversIfNeeded() {
            guard observedWindow !== window else { return }
            observationTokens.forEach(NotificationCenter.default.removeObserver)
            observationTokens.removeAll()
            observedWindow = window
            guard let window else { return }

            let names: [Notification.Name] = [
                NSWindow.didResizeNotification,
                NSWindow.didUpdateNotification,
            ]
            observationTokens = names.map { name in
                NotificationCenter.default.addObserver(
                    forName: name,
                    object: window,
                    queue: .main
                ) { [weak self] _ in
                    self?.scheduleLayout()
                }
            }
        }

        private func scheduleLayout() {
            guard !dismantled, window != nil, !layoutPending else { return }
            layoutPending = true
            let generation = layoutGeneration
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard self.layoutGeneration == generation else { return }
                layoutPending = false
                guard !dismantled, window != nil else { return }
                syncLayout()
            }
        }

        private func syncLayout() {
            guard !dismantled else { return }
            updateWindowObserversIfNeeded()
            guard let window,
                  let frameView = window.contentView?.superview else { return }
            coordinator.update(
                column: column,
                frame: convert(bounds, to: frameView),
                window: window
            )
        }
    }
}

/// Owns both workspace titles so column content never injects competing views into the titlebar.
struct JingyanWorkspaceTitlebarInstaller: NSViewRepresentable {
    let middleTitle: String
    let detailTitle: String
    let coordinator: JingyanWorkspaceTitlebarCoordinator

    func makeNSView(context: Context) -> TrackingView {
        TrackingView(
            middleTitle: middleTitle,
            detailTitle: detailTitle,
            coordinator: coordinator
        )
    }

    func updateNSView(_ nsView: TrackingView, context: Context) {
        nsView.configure(
            middleTitle: middleTitle,
            detailTitle: detailTitle,
            coordinator: coordinator
        )
    }

    static func dismantleNSView(_ nsView: TrackingView, coordinator: ()) {
        nsView.deactivate()
    }

    final class TrackingView: NSView, JingyanWorkspaceTitlebarLayoutInvalidating {
        private let titlebarView: JingyanWorkspaceTitlebarView
        private var coordinator: JingyanWorkspaceTitlebarCoordinator
        private weak var observedWindow: NSWindow?
        private var observationTokens: [NSObjectProtocol] = []
        private var layoutPending = false
        private var missingLayoutAttempts = 0
        private var dismantled = false
        private var layoutGeneration = 0

        init(
            middleTitle: String,
            detailTitle: String,
            coordinator: JingyanWorkspaceTitlebarCoordinator
        ) {
            titlebarView = JingyanWorkspaceTitlebarView(
                middleTitle: middleTitle,
                detailTitle: detailTitle
            )
            self.coordinator = coordinator
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override var isOpaque: Bool { false }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard !dismantled, window != nil else { return }
            coordinator.attach(self)
            updateWindowObserversIfNeeded()
            scheduleTitlebarLayout()
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil {
                detachFromWindow()
            }
            super.viewWillMove(toWindow: newWindow)
        }

        override func layout() {
            super.layout()
            scheduleTitlebarLayout()
        }

        func configure(
            middleTitle: String,
            detailTitle: String,
            coordinator: JingyanWorkspaceTitlebarCoordinator
        ) {
            guard !dismantled else { return }
            if self.coordinator !== coordinator {
                self.coordinator.detach(self)
                self.coordinator = coordinator
            }
            if window != nil {
                coordinator.attach(self)
            }
            titlebarView.configure(
                middleTitle: middleTitle,
                detailTitle: detailTitle
            )
            updateWindowObserversIfNeeded()
            scheduleTitlebarLayout()
        }

        func deactivate() {
            guard !dismantled else { return }
            dismantled = true
            detachFromWindow()
        }

        private func detachFromWindow() {
            layoutGeneration += 1
            layoutPending = false
            titlebarView.removeFromSuperview()
            observationTokens.forEach(NotificationCenter.default.removeObserver)
            observationTokens.removeAll()
            observedWindow = nil
            coordinator.detach(self)
        }

        func scheduleTitlebarLayout() {
            guard !dismantled, window != nil, !layoutPending else { return }
            layoutPending = true
            let generation = layoutGeneration
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard self.layoutGeneration == generation else { return }
                layoutPending = false
                guard !dismantled, window != nil else { return }
                syncLayout()
            }
        }

        private func updateWindowObserversIfNeeded() {
            guard observedWindow !== window else { return }
            observationTokens.forEach(NotificationCenter.default.removeObserver)
            observationTokens.removeAll()
            observedWindow = window
            guard let window else { return }

            let names: [Notification.Name] = [
                NSWindow.didResizeNotification,
                NSWindow.didBecomeKeyNotification,
                NSWindow.didUpdateNotification,
            ]
            observationTokens = names.map { name in
                NotificationCenter.default.addObserver(
                    forName: name,
                    object: window,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.scheduleTitlebarLayout()
                    }
                }
            }
        }

        private func syncLayout() {
            guard !dismantled else { return }
            updateWindowObserversIfNeeded()
            guard let window,
                  let frameView = window.contentView?.superview,
                  let columns = coordinator.frames(in: window) else {
                titlebarView.isHidden = true
                retryMissingLayoutIfNeeded()
                return
            }

            missingLayoutAttempts = 0
            if titlebarView.superview !== frameView {
                titlebarView.removeFromSuperview()
                frameView.addSubview(titlebarView, positioned: .above, relativeTo: nil)
            }

            let titlebarFrame = JingyanWorkspaceTitlebarLayout.frame(
                frameViewBounds: frameView.bounds,
                titlebarCenterY: titlebarCenterY(in: frameView, window: window)
            )
            let controlFrames = titlebarButtonFrames(
                in: frameView,
                titlebarFrame: titlebarFrame
            )
            let middleMinimumX = JingyanWorkspaceTitlebarLayout.minimumLabelX(
                paneFrame: columns.middle,
                controlFrames: controlFrames
            )
            let middleMaximumX = JingyanWorkspaceTitlebarLayout.maximumLabelX(
                paneFrame: columns.middle,
                controlFrames: controlFrames
            )
            let detailMinimumX = JingyanWorkspaceTitlebarLayout.minimumLabelX(
                paneFrame: columns.detail,
                controlFrames: controlFrames
            )
            let detailMaximumX = JingyanWorkspaceTitlebarLayout.maximumLabelX(
                paneFrame: columns.detail,
                controlFrames: controlFrames
            )
            titlebarView.frame = titlebarFrame
            titlebarView.configureFrames(
                middle: JingyanWorkspaceTitlebarLayout.labelFrame(
                    paneFrame: columns.middle,
                    titlebarFrame: titlebarFrame,
                    minimumX: max(
                        trafficLightTrailingX(in: frameView, window: window) + 12,
                        middleMinimumX
                    ),
                    maximumX: middleMaximumX
                ),
                detail: JingyanWorkspaceTitlebarLayout.labelFrame(
                    paneFrame: columns.detail,
                    titlebarFrame: titlebarFrame,
                    minimumX: detailMinimumX,
                    maximumX: detailMaximumX
                )
            )
            titlebarView.isHidden = false
        }

        private func retryMissingLayoutIfNeeded() {
            guard missingLayoutAttempts < 4 else { return }
            missingLayoutAttempts += 1
            scheduleTitlebarLayout()
        }

        private func titlebarCenterY(in frameView: NSView, window: NSWindow) -> CGFloat {
            guard let closeButton = window.standardWindowButton(.closeButton),
                  let buttonSuperview = closeButton.superview else {
                return frameView.bounds.maxY - JingyanWorkspaceTitlebarLayout.height / 2
            }
            let center = NSPoint(x: closeButton.frame.midX, y: closeButton.frame.midY)
            return buttonSuperview.convert(center, to: frameView).y
        }

        private func trafficLightTrailingX(in frameView: NSView, window: NSWindow) -> CGFloat {
            let buttonTypes: [NSWindow.ButtonType] = [
                .closeButton,
                .miniaturizeButton,
                .zoomButton,
            ]
            return buttonTypes.compactMap { type -> CGFloat? in
                guard let button = window.standardWindowButton(type),
                      let buttonSuperview = button.superview else { return nil }
                let point = NSPoint(x: button.frame.maxX, y: button.frame.midY)
                return buttonSuperview.convert(point, to: frameView).x
            }
            .max() ?? 0
        }

        private func titlebarButtonFrames(
            in frameView: NSView,
            titlebarFrame: CGRect
        ) -> [CGRect] {
            let views = allViews(in: frameView)
            return views.compactMap { view -> CGRect? in
                let frame = view.convert(view.bounds, to: frameView)
                let role = view.accessibilityRole()
                let toolbarGroup = role == .group
                    && frame.height <= titlebarFrame.height
                    && frame.width <= 200
                let interactive = view is NSButton || role == .button || toolbarGroup
                guard interactive,
                      visible(view, through: frameView),
                      frame.intersects(titlebarFrame) else {
                    return nil
                }
                return frame
            }
        }

        private func allViews(in root: NSView) -> [NSView] {
            [root] + root.subviews.flatMap(allViews(in:))
        }

        private func visible(_ view: NSView, through root: NSView) -> Bool {
            var candidate: NSView? = view
            while let current = candidate, current !== root {
                guard !current.isHidden, current.alphaValue > 0.001 else { return false }
                candidate = current.superview
            }
            return candidate === root
        }
    }
}

final class JingyanWorkspaceTitlebarView: NSView {
    private let middleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private var middleFrame = CGRect.zero
    private var detailFrame = CGRect.zero

    init(middleTitle: String, detailTitle: String) {
        super.init(frame: .zero)
        configureLabel(middleLabel)
        configureLabel(detailLabel)
        addSubview(middleLabel)
        addSubview(detailLabel)
        configure(middleTitle: middleTitle, detailTitle: detailTitle)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    func configure(middleTitle: String, detailTitle: String) {
        middleLabel.stringValue = middleTitle
        detailLabel.stringValue = detailTitle
    }

    func configureFrames(middle: CGRect, detail: CGRect) {
        middleFrame = middle
        detailFrame = detail
        applyLabelFrames()
    }

    override func layout() {
        super.layout()
        applyLabelFrames()
    }

    private func applyLabelFrames() {
        middleLabel.frame = verticallyCenteredLabelFrame(middleFrame, label: middleLabel)
        detailLabel.frame = verticallyCenteredLabelFrame(detailFrame, label: detailLabel)
    }

    private func configureLabel(_ label: NSTextField) {
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.backgroundColor = .clear
        label.isEditable = false
        label.isSelectable = false
    }

    private func verticallyCenteredLabelFrame(
        _ availableFrame: CGRect,
        label: NSTextField
    ) -> CGRect {
        let labelHeight = min(availableFrame.height, ceil(label.intrinsicContentSize.height))
        return CGRect(
            x: availableFrame.minX,
            y: floor(availableFrame.midY - labelHeight / 2),
            width: availableFrame.width,
            height: labelHeight
        )
    }
}
