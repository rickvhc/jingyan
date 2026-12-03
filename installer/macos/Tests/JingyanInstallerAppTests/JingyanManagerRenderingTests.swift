import AppKit
import JingyanInstallerCore
import SwiftUI
import XCTest
@testable import JingyanInstallerApp

@MainActor
final class JingyanManagerRenderingTests: XCTestCase {
    func testResourcePresentationUsesDistinctSemanticIcons() {
        XCTAssertTrue(
            JingyanResourcePresentation.failure(
                resourceType: .jingyan,
                kind: JingyanKind.failure.rawValue
            )
        )
        XCTAssertEqual(
            JingyanResourcePresentation.typeTitleKey(
                resourceType: .jingyan,
                kind: JingyanKind.failure.rawValue
            ),
            "library.type.failure"
        )
        XCTAssertEqual(
            JingyanResourcePresentation.icon(
                resourceType: .jingyan,
                kind: JingyanKind.failure.rawValue
            ),
            "exclamationmark.triangle.fill"
        )
        XCTAssertEqual(
            JingyanResourcePresentation.icon(
                resourceType: .jingyan,
                kind: JingyanKind.solution.rawValue
            ),
            "note.text"
        )
        XCTAssertEqual(
            JingyanResourcePresentation.icon(
                resourceType: .skill,
                kind: ""
            ),
            "hammer"
        )
    }

    func testSkillSidebarUsesTheSameHammerIconAsResourceRows() async throws {
        let source = try String(
            contentsOf: sourceFile(named: "JingyanManagerView.swift"),
            encoding: .utf8
        )

        XCTAssertTrue(source.contains("systemImage: \"hammer\""))
        XCTAssertFalse(source.contains("\"wand.and.stars\""))
    }

    func testManagerSourceIncludesFailureExclusionNotice() async throws {
        let source = try String(
            contentsOf: sourceFile(named: "JingyanManagerView.swift"),
            encoding: .utf8
        )

        XCTAssertInOrder(
            [
                "JingyanLibraryViewModel.jingyanFilterID",
                "JingyanLibraryViewModel.failuresFilterID",
                "JingyanLibraryViewModel.skillsFilterID",
            ],
            in: source
        )
        XCTAssertTrue(source.contains("library.failure_notice.title"))
        XCTAssertTrue(source.contains("library.failure_notice.message"))
    }

    func testManagerUsesCardOwnedSelectionAndExplicitBatchControls() async throws {
        let source = try String(
            contentsOf: sourceFile(named: "JingyanManagerView.swift"),
            encoding: .utf8
        )

        XCTAssertFalse(source.contains("List(\n                        selection:"))
        XCTAssertTrue(source.contains("ScrollView(.vertical, showsIndicators: false)"))
        XCTAssertTrue(source.contains("LazyVStack(spacing:"))
        XCTAssertTrue(source.contains("library.batch_export"))
        XCTAssertTrue(source.contains("library.selection.select_all"))
        XCTAssertTrue(source.contains("library.selection.clear"))
        XCTAssertTrue(source.contains("viewModel.toggleDocumentSelection(document)"))
    }

    func testDocumentCardsKeepOneHeightOneTitleLineAndUseSingleLayerExportIcons() async throws {
        let source = try String(
            contentsOf: sourceFile(named: "JingyanManagerView.swift"),
            encoding: .utf8
        )

        XCTAssertTrue(source.contains("static let documentRowHeight: CGFloat = 88"))
        XCTAssertTrue(source.contains("static let documentTitleLineLimit = 1"))
        XCTAssertTrue(
            source.contains(".frame(height: JingyanManagerMetrics.documentRowHeight)")
        )
        XCTAssertFalse(source.contains("minHeight: 66"))
        XCTAssertTrue(source.contains("\"square.and.arrow.up\""))
        XCTAssertFalse(source.contains("\"square.and.arrow.up.on.square\""))
        XCTAssertTrue(source.contains("\"xmark.circle\""))
        XCTAssertEqual(
            source.components(
                separatedBy: ".lineLimit(JingyanManagerMetrics.documentTitleLineLimit)"
            ).count - 1,
            2
        )
        XCTAssertFalse(source.contains(".lineLimit(2, reservesSpace: true)"))
        XCTAssertTrue(source.contains("ViewThatFits(in: .vertical)"))
        XCTAssertTrue(source.contains(".accessibilityValue(accessibilitySummary)"))
    }

    func testDocumentCardDoesNotReserveAHiddenSelectorSlot() async throws {
        let source = try String(
            contentsOf: sourceFile(named: "JingyanManagerView.swift"),
            encoding: .utf8
        )
        let rowStart = try XCTUnwrap(source.range(of: "private struct JingyanDocumentRow"))
        let readerStart = try XCTUnwrap(source.range(of: "private struct JingyanReaderPane"))
        let rowSource = String(source[rowStart.lowerBound..<readerStart.lowerBound])

        XCTAssertTrue(rowSource.contains("if selectionVisible {"))
        XCTAssertFalse(rowSource.contains(".opacity(selectionVisible ? 1 : 0)"))
    }

    func testDocumentCardUsesSpacingOnlyAroundVisibleContent() async throws {
        let source = try String(
            contentsOf: sourceFile(named: "JingyanManagerView.swift"),
            encoding: .utf8
        )
        let rowStart = try XCTUnwrap(source.range(of: "private struct JingyanDocumentRow"))
        let readerStart = try XCTUnwrap(source.range(of: "private struct JingyanReaderPane"))
        let rowSource = String(source[rowStart.lowerBound..<readerStart.lowerBound])

        XCTAssertInOrder(
            [
                "HStack(alignment: .top, spacing: 0)",
                "Image(systemName: resourceIcon)",
                ".padding(.trailing, 10)",
                "ViewThatFits(in: .vertical)",
                ".frame(maxWidth: .infinity, alignment: .leading)",
                ".layoutPriority(1)",
                "if selectionVisible {",
                "Image(systemName: selected ?",
                ".padding(.leading, 10)",
            ],
            in: rowSource
        )
        XCTAssertEqual(
            rowSource.components(
                separatedBy: ".frame(maxWidth: .infinity, alignment: .leading)"
            ).count - 1,
            2
        )
        XCTAssertFalse(rowSource.contains("Spacer(minLength: 0)"))
    }

    func testImportPickerAcceptsOneZipAndExportUsesSavePanel() async throws {
        let managerSource = try String(
            contentsOf: sourceFile(named: "JingyanManagerView.swift"),
            encoding: .utf8
        )
        let sheetSource = try String(
            contentsOf: sourceFile(named: "ImportResourceSheet.swift"),
            encoding: .utf8
        )

        XCTAssertTrue(managerSource.contains("panel.allowedContentTypes = [.zip]"))
        XCTAssertTrue(managerSource.contains("panel.allowsMultipleSelection = false"))
        XCTAssertTrue(managerSource.contains("archiveURL: archive"))
        XCTAssertTrue(managerSource.contains("let panel = NSSavePanel()"))
        XCTAssertTrue(managerSource.contains("panel.nameFieldStringValue"))
        XCTAssertTrue(sheetSource.contains("let archiveURL: URL"))
        XCTAssertTrue(sheetSource.contains("viewModel.importArchive"))
        XCTAssertTrue(sheetSource.contains(".alert("))
        XCTAssertTrue(sheetSource.contains("viewModel.clearError()"))
    }

    func testExportPickerUsesLowercaseJingyanArchiveNameForEverySelection() async throws {
        let source = try String(
            contentsOf: sourceFile(named: "JingyanManagerView.swift"),
            encoding: .utf8
        )

        XCTAssertTrue(source.contains("panel.nameFieldStringValue = \"jingyan.zip\""))
        XCTAssertFalse(source.contains("suggestedExportArchiveName"))
    }

    func testManagerRendersAtMinimumSupportedWindowSize() async throws {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(
            "jingyan-render-tests-\(UUID().uuidString)",
            isDirectory: true
        )
        defer { try? FileManager.default.removeItem(at: temporary) }
        let home = temporary.appendingPathComponent("home", isDirectory: true)
        let service = JingyanLibraryService()
        let resourceRoot = home.appendingPathComponent(".jingyan", isDirectory: true)
        try makeJingyan(
            packageName: "swiftui-window-layout-stability",
            title: "SwiftUI window layout stability",
            kind: .solution,
            body: """
            # SwiftUI window layout stability

            ## Stable layout rules

            Keep **content origins** stable across state changes.

            - Use native split views.
            - Verify the minimum window size.

            > Keep the window geometry stable while the content changes.

            ---

            ```swift
            window.layoutIfNeeded()
            ```
            """,
            root: resourceRoot
        )
        try makeJingyan(
            packageName: "release-workflow",
            title: "Release workflow",
            kind: .workflow,
            body: "# Release workflow",
            root: resourceRoot
        )
        let viewModel = JingyanLibraryViewModel(service: service, home: home)
        await viewModel.refresh()
        viewModel.selectFilter(JingyanLibraryViewModel.jingyanFilterID)
        if let stabilityDocument = viewModel.documents.first(
            where: { $0.title == "SwiftUI window layout stability" }
        ) {
            viewModel.selectDocument(stabilityDocument)
        }
        XCTAssertEqual(viewModel.selectedDocumentIDs.count, 1)

        let size = NSSize(width: 900, height: 620)
        let host = NSHostingView(
            rootView: JingyanManagerView(viewModel: viewModel)
                .frame(width: size.width, height: size.height)
        )
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: host.bounds,
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        await settle(window: window, host: host)
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        assertSystemOwnedThreeColumnSplit(in: host)

        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)

        XCTAssertGreaterThanOrEqual(bitmap.pixelsWide, Int(size.width))
        XCTAssertGreaterThanOrEqual(bitmap.pixelsHigh, Int(size.height))
        XCTAssertNotNil(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2))

        try assertWorkspaceSurfacesMatch(in: bitmap)

        if let outputPath = ProcessInfo.processInfo.environment["JINGYAN_UI_SNAPSHOT_PATH"],
           let data = bitmap.representation(using: .png, properties: [:]) {
            try data.write(to: URL(fileURLWithPath: outputPath), options: .atomic)
        }

        window.appearance = NSAppearance(named: .darkAqua)
        await settle(window: window, host: host)
        let darkBitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: darkBitmap)
        try assertWorkspaceSurfacesMatch(in: darkBitmap)
        if let outputPath = ProcessInfo.processInfo.environment[
            "JINGYAN_DARK_UI_SNAPSHOT_PATH"
        ], let data = darkBitmap.representation(using: .png, properties: [:]) {
            try data.write(to: URL(fileURLWithPath: outputPath), options: .atomic)
        }
        window.orderOut(nil)
    }

    func testSettingsRenderAtMinimumSupportedWindowSize() async throws {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(
            "jingyan-settings-render-tests-\(UUID().uuidString)",
            isDirectory: true
        )
        defer { try? FileManager.default.removeItem(at: temporary) }
        let home = temporary.appendingPathComponent("home", isDirectory: true)
        let viewModel = JingyanLibraryViewModel(home: home)
        let navigation = JingyanManagerNavigation()
        navigation.showSettings()

        let size = NSSize(width: 900, height: 620)
        let host = NSHostingView(
            rootView: JingyanManagerView(
                viewModel: viewModel,
                navigation: navigation
            )
            .environment(\.locale, Locale(identifier: "en"))
            .frame(width: size.width, height: size.height)
        )
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: host.bounds,
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        await settle(window: window, host: host)
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()

        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)

        XCTAssertGreaterThanOrEqual(bitmap.pixelsWide, Int(size.width))
        XCTAssertGreaterThanOrEqual(bitmap.pixelsHigh, Int(size.height))
        XCTAssertNotNil(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2))
        try assertWorkspaceSurfacesMatch(in: bitmap, sampleY: 0.46)

        if let outputPath = ProcessInfo.processInfo.environment["JINGYAN_SETTINGS_UI_SNAPSHOT_PATH"],
           let data = bitmap.representation(using: .png, properties: [:]) {
            try data.write(to: URL(fileURLWithPath: outputPath), options: .atomic)
        }
        window.orderOut(nil)
    }

    func testVisibleRowsHandleModifiersAndContextSelectionWithoutMovingCards() async throws {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(
            "jingyan-selection-render-\(UUID().uuidString)", isDirectory: true
        )
        defer { try? FileManager.default.removeItem(at: temporary) }
        let home = temporary.appendingPathComponent("home", isDirectory: true)
        let service = JingyanLibraryService()
        let resourceRoot = home.appendingPathComponent(".jingyan", isDirectory: true)
        for name in ["alpha", "beta", "charlie"] {
            try makeJingyan(
                packageName: name, title: name, kind: .solution, body: "# \(name)", root: resourceRoot
            )
        }
        let viewModel = JingyanLibraryViewModel(service: service, home: home)
        await viewModel.refresh()
        let size = NSSize(width: 900, height: 620)
        let host = NSHostingView(rootView: JingyanManagerView(viewModel: viewModel)
            .frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: host.bounds, styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        await settle(window: window, host: host)

        func event(
            _ type: NSEvent.EventType,
            modifiers: NSEvent.ModifierFlags = [],
            location: NSPoint = .zero
        ) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: location, modifierFlags: modifiers, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ))
        }
        func rows(in view: NSView) -> [JingyanResourceRowEventView] {
            if let row = view as? JingyanResourceRowEventView { return [row] }
            return view.subviews.flatMap { rows(in: $0) }
        }
        func click(_ row: NSView, modifiers: NSEvent.ModifierFlags = []) throws {
            let location = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
            // Deliver only to this test window, never the system event stream.
            window.sendEvent(try event(.leftMouseDown, modifiers: modifiers, location: location))
            window.sendEvent(try event(.leftMouseUp, modifiers: modifiers, location: location))
        }
        let documents = viewModel.filteredDocuments
        XCTAssertEqual(documents.count, 3)
        let renderedRows = rows(in: host)
        XCTAssertEqual(renderedRows.count, 3)
        let first = try XCTUnwrap(renderedRows.first { $0.identifier?.rawValue == documents[0].id })
        let second = try XCTUnwrap(renderedRows.first { $0.identifier?.rawValue == documents[1].id })
        let third = try XCTUnwrap(renderedRows.first { $0.identifier?.rawValue == documents[2].id })
        let originalFrame = first.convert(first.bounds, to: host)
        XCTAssertEqual(originalFrame.height, 88)
        // hitTest takes its point in the receiver's superview, not the flipped hosting view.
        let center = first.convert(NSPoint(x: first.bounds.midX, y: first.bounds.midY), to: host.superview)
        XCTAssertTrue(
            host.hitTest(center) === first,
            "The visible card must receive mouse events through the hosting and scroll views"
        )

        try click(first)
        try click(third, modifiers: .command)
        await settle(window: window, host: host)
        XCTAssertEqual(viewModel.selectedDocumentIDs, [documents[0].id, documents[2].id])
        XCTAssertEqual(first.convert(first.bounds, to: host), originalFrame)

        let selectedMenu = try XCTUnwrap(first.menu(for: event(.rightMouseDown)))
        XCTAssertEqual(selectedMenu.items.filter { !$0.isSeparatorItem }.count, 2)
        XCTAssertEqual(viewModel.selectedDocumentIDs, [documents[0].id, documents[2].id])
        // Replace only the save-panel boundary; the menu action and ZIP exporter remain real.
        let archive = temporary.appendingPathComponent("context-selection.zip")
        var exported: URL?
        let exportFinished = expectation(description: "Context export finished")
        first.exportAction = {
            Task {
                exported = await viewModel.exportSelected(to: archive)
                exportFinished.fulfill()
            }
        }
        let exportItem = try XCTUnwrap(selectedMenu.items.first)
        XCTAssertTrue(NSApplication.shared.sendAction(
            try XCTUnwrap(exportItem.action), to: exportItem.target, from: exportItem
        ))
        await fulfillment(of: [exportFinished], timeout: 5)
        XCTAssertEqual(exported, archive)
        let extracted = temporary.appendingPathComponent("extracted", isDirectory: true)
        try FileManager.default.createDirectory(at: extracted, withIntermediateDirectories: true)
        let extraction = Process()
        extraction.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        extraction.arguments = ["-x", "-k", archive.path, extracted.path]
        try extraction.run()
        extraction.waitUntilExit()
        XCTAssertEqual(extraction.terminationStatus, 0)
        XCTAssertEqual(
            Set(try FileManager.default.contentsOfDirectory(atPath: extracted.path)),
            [documents[0].packageName, documents[2].packageName]
        )

        if let path = ProcessInfo.processInfo.environment["JINGYAN_SELECTION_UI_SNAPSHOT_PATH"] {
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
        _ = second.menu(for: try event(.rightMouseDown))
        XCTAssertEqual(viewModel.selectedDocumentIDs, [documents[1].id])

        try click(first, modifiers: .shift)
        XCTAssertEqual(viewModel.selectedDocumentIDs, [documents[0].id, documents[1].id])
        window.appearance = NSAppearance(named: .darkAqua)
        await settle(window: window, host: host)
        XCTAssertEqual(first.convert(first.bounds, to: host), originalFrame)
        XCTAssertTrue(renderedRows.allSatisfy { $0.frame.height == 88 })
    }

    func testDocumentCardsUseCompactLayoutAtAccessibilityTextSize() async throws {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(
            "jingyan-accessibility-render-tests-\(UUID().uuidString)",
            isDirectory: true
        )
        defer { try? FileManager.default.removeItem(at: temporary) }
        let home = temporary.appendingPathComponent("home", isDirectory: true)
        let service = JingyanLibraryService()
        let resourceRoot = home.appendingPathComponent(".jingyan", isDirectory: true)
        try makeJingyan(
            packageName: "long-accessibility-title",
            title: "A long jingyan title that needs a compact accessible card layout",
            kind: .solution,
            body: "# Accessible card layout",
            root: resourceRoot
        )
        let viewModel = JingyanLibraryViewModel(service: service, home: home)
        await viewModel.refresh()

        let size = NSSize(width: 900, height: 620)
        let host = NSHostingView(
            rootView: JingyanManagerView(viewModel: viewModel)
                .environment(\.dynamicTypeSize, .accessibility3)
                .frame(width: size.width, height: size.height)
        )
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: host.bounds,
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        await settle(window: window, host: host)

        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        XCTAssertGreaterThanOrEqual(bitmap.pixelsWide, Int(size.width))
        XCTAssertGreaterThanOrEqual(bitmap.pixelsHigh, Int(size.height))
        if let outputPath = ProcessInfo.processInfo.environment[
            "JINGYAN_ACCESSIBILITY_UI_SNAPSHOT_PATH"
        ], let data = bitmap.representation(using: .png, properties: [:]) {
            try data.write(to: URL(fileURLWithPath: outputPath), options: .atomic)
        }
        window.orderOut(nil)
    }

    func testInstallationSettingsKeepSplitViewInsideWindowBounds() async throws {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(
            "jingyan-installation-layout-tests-\(UUID().uuidString)",
            isDirectory: true
        )
        defer { try? FileManager.default.removeItem(at: temporary) }
        let home = temporary.appendingPathComponent("home", isDirectory: true)
        let viewModel = JingyanLibraryViewModel(home: home)
        let navigation = JingyanManagerNavigation()
        navigation.showSettings()

        let size = NSSize(width: 900, height: 620)
        let host = NSHostingView(
            rootView: JingyanManagerView(
                viewModel: viewModel,
                navigation: navigation
            )
            .environment(\.locale, Locale(identifier: "en"))
            .frame(width: size.width, height: size.height)
        )
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: host.bounds,
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.contentView = host
        window.makeKeyAndOrderFront(nil)

        await settle(window: window, host: host)
        assertSplitViewsInsideHost(host)

        navigation.settingsSection = .installation
        await settle(window: window, host: host)
        assertSplitViewsInsideHost(host)

        navigation.showLibrary()
        await settle(window: window, host: host)
        assertSplitViewsInsideHost(host)
        window.orderOut(nil)
    }

    private func makeJingyan(
        packageName: String,
        title: String,
        kind: JingyanKind,
        body: String,
        root: URL
    ) throws {
        let package = root.appendingPathComponent(packageName, isDirectory: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        let contents = """
        ---
        id: \(UUID().uuidString.lowercased())
        title: \(title)
        created_at: 2026-08-12
        updated_at: 2026-08-12
        kind: \(kind.rawValue)
        ---

        \(body)
        """ + "\n"
        try Data(contents.utf8).write(to: package.appendingPathComponent("JINGYAN.md"))
    }

    private func sourceFile(named name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/JingyanInstallerApp")
            .appendingPathComponent(name)
    }

    private func XCTAssertInOrder(
        _ values: [String],
        in contents: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        var searchStart = contents.startIndex
        for value in values {
            guard let range = contents.range(of: value, range: searchStart..<contents.endIndex) else {
                XCTFail("Missing ordered value: \(value)", file: file, line: line)
                return
            }
            searchStart = range.upperBound
        }
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }

    private func colorDistance(_ lhs: NSColor, _ rhs: NSColor) -> CGFloat {
        abs(lhs.redComponent - rhs.redComponent)
            + abs(lhs.greenComponent - rhs.greenComponent)
            + abs(lhs.blueComponent - rhs.blueComponent)
    }

    private func assertWorkspaceSurfacesMatch(
        in bitmap: NSBitmapImageRep,
        sampleY: Double = 0.18,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let middleSurface = try XCTUnwrap(
            bitmap.colorAt(
                x: Int(Double(bitmap.pixelsWide) * 0.38),
                y: Int(Double(bitmap.pixelsHigh) * sampleY)
            )?.usingColorSpace(.deviceRGB),
            file: file,
            line: line
        )
        let detailSurface = try XCTUnwrap(
            bitmap.colorAt(
                x: Int(Double(bitmap.pixelsWide) * 0.78),
                y: Int(Double(bitmap.pixelsHigh) * sampleY)
            )?.usingColorSpace(.deviceRGB),
            file: file,
            line: line
        )
        XCTAssertLessThanOrEqual(
            colorDistance(middleSurface, detailSurface),
            0.035,
            "The middle and detail columns must share one content surface",
            file: file,
            line: line
        )
    }

    private func settle(window: NSWindow, host: NSView) async {
        for _ in 0..<8 {
            await withCheckedContinuation { continuation in
                DispatchQueue.main.async { continuation.resume() }
            }
            window.layoutIfNeeded()
            host.layoutSubtreeIfNeeded()
        }
    }

    private func assertSplitViewsInsideHost(
        _ host: NSView,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let splitViews = descendants(of: host).compactMap { $0 as? NSSplitView }
        XCTAssertFalse(splitViews.isEmpty, file: file, line: line)
        for splitView in splitViews {
            let frame = splitView.convert(splitView.bounds, to: host)
            let context = "split=\(type(of: splitView)) frameInHost=\(frame) "
                + "host=\(host.bounds)"
            XCTAssertGreaterThanOrEqual(
                frame.minX,
                host.bounds.minX - 1,
                context,
                file: file,
                line: line
            )
            XCTAssertLessThanOrEqual(
                frame.maxX,
                host.bounds.maxX + 1,
                context,
                file: file,
                line: line
            )
            XCTAssertGreaterThanOrEqual(
                frame.minY,
                host.bounds.minY - 1,
                context,
                file: file,
                line: line
            )
            XCTAssertLessThanOrEqual(
                frame.maxY,
                host.bounds.maxY + 1,
                context,
                file: file,
                line: line
            )
        }
    }

    private func assertSystemOwnedThreeColumnSplit(
        in host: NSView,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let workspaceSplits = descendants(of: host).compactMap { view -> NSSplitView? in
            guard let splitView = view as? NSSplitView,
                  splitView.isVertical,
                  splitView.arrangedSubviews.count >= 3 else {
                return nil
            }
            return splitView
        }
        XCTAssertEqual(
            workspaceSplits.count,
            1,
            "The sidebar, middle, and detail must live in one system-owned split view",
            file: file,
            line: line
        )
    }
}
