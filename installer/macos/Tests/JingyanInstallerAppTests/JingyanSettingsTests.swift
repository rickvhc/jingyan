import AppKit
import XCTest
@testable import JingyanInstallerApp

@MainActor
final class JingyanSettingsTests: XCTestCase {
    func testLanguageChoicesResolveOnlySupportedLocalizations() {
        XCTAssertEqual(
            JingyanAppLanguage.system.localizationIdentifier(
                preferredLanguages: ["zh-Hant-HK", "en-US"]
            ),
            "zh-Hans"
        )
        XCTAssertEqual(
            JingyanAppLanguage.system.localizationIdentifier(
                preferredLanguages: ["fr-FR", "en-GB"]
            ),
            "en"
        )
        XCTAssertEqual(
            JingyanAppLanguage.simplifiedChinese.localizationIdentifier(
                preferredLanguages: ["en-US"]
            ),
            "zh-Hans"
        )
        XCTAssertEqual(
            JingyanAppLanguage.english.localizationIdentifier(
                preferredLanguages: ["zh-Hans"]
            ),
            "en"
        )
    }

    func testSettingsNavigationStartsInGeneralAndReturnsToLibrary() {
        let navigation = JingyanManagerNavigation()

        navigation.showSettings()

        XCTAssertEqual(navigation.destination, .settings)
        XCTAssertEqual(navigation.settingsSection, .general)

        navigation.settingsSection = .installation
        navigation.showLibrary()

        XCTAssertEqual(navigation.destination, .library)
        XCTAssertEqual(navigation.settingsSection, .installation)
    }

    func testSettingsExposeGeneralAndInstallationConfigurationGroups() {
        XCTAssertEqual(JingyanSettingsSection.allCases, [.general, .installation, .repositories, .updates])
    }

    func testWindowChromeLetsColumnBackgroundsFillTheTitlebar() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_180, height: 740),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )

        JingyanWindowChromeConfigurator.configure(window)

        XCTAssertTrue(window.styleMask.contains(.fullSizeContentView))
        XCTAssertTrue(window.titlebarAppearsTransparent)
        XCTAssertEqual(window.titleVisibility, .hidden)
        XCTAssertFalse(window.isMovableByWindowBackground)
    }

    func testManagerUsesOneSystemOwnedThreeColumnLayout() throws {
        let managerSource = try source(named: "JingyanManagerView.swift")
        let settingsSource = try source(named: "JingyanSettingsView.swift")

        XCTAssertTrue(
            managerSource.contains("} content: {"),
            "NavigationSplitView must own the sidebar, middle, and detail columns"
        )
        XCTAssertFalse(
            managerSource.contains("JingyanWorkspaceSplitView("),
            "Do not nest a custom AppKit split view inside NavigationSplitView"
        )
        XCTAssertFalse(managerSource.contains("JingyanSettingsPaneTitlebarInstaller"))
        XCTAssertFalse(settingsSource.contains("JingyanSettingsPaneTitlebarInstaller"))
        XCTAssertTrue(managerSource.contains("ToolbarItemGroup(placement: .primaryAction)"))
        XCTAssertEqual(
            managerSource.components(separatedBy: "JingyanWorkspaceTitlebarInstaller(").count - 1,
            1,
            "The complete workspace must install exactly one titlebar owner"
        )
    }

    func testWorkspaceTitlebarUsesTheActualWindowAndColumnFrames() {
        let titlebarFrame = JingyanWorkspaceTitlebarLayout.frame(
            frameViewBounds: CGRect(x: 0, y: 0, width: 1_180, height: 740),
            titlebarCenterY: 714
        )
        let middleLabelFrame = JingyanWorkspaceTitlebarLayout.labelFrame(
            paneFrame: CGRect(x: 240, y: 0, width: 340, height: 688),
            titlebarFrame: titlebarFrame
        )
        let detailLabelFrame = JingyanWorkspaceTitlebarLayout.labelFrame(
            paneFrame: CGRect(x: 581, y: 0, width: 599, height: 688),
            titlebarFrame: titlebarFrame
        )

        XCTAssertEqual(titlebarFrame, CGRect(x: 0, y: 688, width: 1_180, height: 52))
        XCTAssertEqual(middleLabelFrame, CGRect(x: 256, y: 0, width: 308, height: 52))
        XCTAssertEqual(detailLabelFrame, CGRect(x: 597, y: 0, width: 567, height: 52))
    }

    func testWorkspaceTitleStartsAfterVisibleToolbarControlsInItsColumn() {
        let paneFrame = CGRect(x: 240, y: 0, width: 340, height: 688)
        let controlFrames = [
            CGRect(x: 252, y: 690, width: 32, height: 32),
            CGRect(x: 296, y: 690, width: 32, height: 32),
            CGRect(x: 340, y: 690, width: 32, height: 32),
            CGRect(x: 600, y: 690, width: 32, height: 32),
        ]

        XCTAssertEqual(
            JingyanWorkspaceTitlebarLayout.minimumLabelX(
                paneFrame: paneFrame,
                controlFrames: controlFrames
            ),
            384
        )
    }

    func testWorkspaceDetailTitleEndsBeforeVisibleToolbarControlsInItsColumn() {
        let titlebarFrame = CGRect(x: 0, y: 688, width: 1_180, height: 52)
        let paneFrame = CGRect(x: 581, y: 0, width: 599, height: 688)
        let controlFrames = [
            CGRect(x: 1_120, y: 690, width: 40, height: 32),
            CGRect(x: 540, y: 690, width: 60, height: 32),
        ]

        let maximumX = JingyanWorkspaceTitlebarLayout.maximumLabelX(
            paneFrame: paneFrame,
            controlFrames: controlFrames
        )
        let labelFrame = JingyanWorkspaceTitlebarLayout.labelFrame(
            paneFrame: paneFrame,
            titlebarFrame: titlebarFrame,
            maximumX: maximumX
        )

        XCTAssertEqual(maximumX, 1_108)
        XCTAssertEqual(labelFrame, CGRect(x: 597, y: 0, width: 511, height: 52))
    }

    func testWorkspaceTitlebarAppliesUpdatedFramesSynchronously() throws {
        let titlebar = JingyanWorkspaceTitlebarView(
            middleTitle: "Resources",
            detailTitle: "Details"
        )
        titlebar.frame = CGRect(x: 0, y: 688, width: 1_180, height: 52)

        titlebar.configureFrames(
            middle: CGRect(x: 386, y: 0, width: 186, height: 52),
            detail: CGRect(x: 605, y: 0, width: 559, height: 52)
        )

        let middleLabel = try XCTUnwrap(titlebar.subviews.first)
        let detailLabel = try XCTUnwrap(titlebar.subviews.last)
        XCTAssertEqual(middleLabel.frame.minX, 386)
        XCTAssertEqual(detailLabel.frame.minX, 605)
    }

    func testWorkspaceTitlebarUsesExplicitColumnTrackersInsteadOfPrivateSplitGeometry() throws {
        let managerSource = try source(named: "JingyanManagerView.swift")
        let titlebarSource = try source(named: "JingyanWorkspaceSplitView.swift")

        XCTAssertEqual(
            managerSource.components(
                separatedBy: "JingyanWorkspaceColumnFrameTracker("
            ).count - 1,
            2
        )
        XCTAssertFalse(titlebarSource.contains("arrangedSubviews"))
    }

    func testWorkspaceTitlebarDismantleCannotReattachQueuedLayoutWork() throws {
        let titlebarSource = try source(named: "JingyanWorkspaceSplitView.swift")

        XCTAssertTrue(titlebarSource.contains("nsView.deactivate()"))
        XCTAssertTrue(titlebarSource.contains("private var dismantled = false"))
        XCTAssertTrue(titlebarSource.contains("private var layoutGeneration = 0"))
        XCTAssertTrue(titlebarSource.contains("guard !dismantled, window != nil"))
    }

    func testColumnFrameTrackerDismantleCannotPublishQueuedLayoutWork() throws {
        let source = try source(named: "JingyanWorkspaceSplitView.swift")
        let trackerSource = try XCTUnwrap(
            source.components(separatedBy: "/// Owns both workspace titles").first
        )

        XCTAssertTrue(trackerSource.contains("nsView.deactivate()"))
        XCTAssertTrue(trackerSource.contains("private var dismantled = false"))
        XCTAssertTrue(trackerSource.contains("private var layoutGeneration = 0"))
        XCTAssertTrue(trackerSource.contains("guard !dismantled, window != nil"))
    }

    func testWorkspaceTitlebarDoesNotDrawAnIndependentMaterial() throws {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sourceURL = packageRoot
            .appendingPathComponent("Sources")
            .appendingPathComponent("JingyanInstallerApp")
            .appendingPathComponent("JingyanWorkspaceSplitView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertFalse(source.contains("NSVisualEffectView"))
        XCTAssertFalse(source.contains("backgroundView.material"))
    }

    func testSettingsRowPlacesItsControlAtTheTrailingEdge() {
        let rowBounds = CGRect(x: 0, y: 0, width: 560, height: 44)
        let controlSize = CGSize(width: 99, height: 24)

        let origin = JingyanSettingsTrailingControlLayout.controlOrigin(
            in: rowBounds,
            controlSize: controlSize
        )

        XCTAssertEqual(origin, CGPoint(x: 461, y: 10))
    }

    func testSettingsScrollContentFillsTheAvailableViewport() {
        XCTAssertEqual(
            JingyanSettingsScrollLayout.minimumContentHeight(
                viewportHeight: 688
            ),
            688
        )
        XCTAssertEqual(
            JingyanSettingsScrollLayout.minimumContentHeight(
                viewportHeight: -1
            ),
            0
        )
    }

    func testSettingsSectionListUsesConsistentHeaderSeparatorMetrics() throws {
        let settingsSource = try source(named: "JingyanSettingsView.swift")

        XCTAssertEqual(JingyanSettingsSectionListStyle.headerHeight, 52)
        XCTAssertEqual(JingyanSettingsSectionListStyle.separatorOpacity, 0.12)
        XCTAssertFalse(settingsSource.contains("List(selection:"))
        XCTAssertTrue(settingsSource.contains("Divider().opacity("))
        XCTAssertTrue(settingsSource.contains("JingyanSettingsSectionRow("))
    }

    func testCustomActiveRowsShareOneBackgroundToken() throws {
        let surfaceSource = try source(named: "JingyanGlass.swift")
        let managerSource = try source(named: "JingyanManagerView.swift")
        let settingsSource = try source(named: "JingyanSettingsView.swift")
        let activeBackground = "JingyanSurfaceStyle.activeBackground"

        XCTAssertTrue(surfaceSource.contains("static var activeBackground: Color"))
        XCTAssertTrue(surfaceSource.contains("Color.orange.opacity(0.16)"))
        XCTAssertEqual(
            managerSource.components(separatedBy: activeBackground).count - 1,
            3
        )
        XCTAssertEqual(
            settingsSource.components(separatedBy: activeBackground).count - 1,
            1
        )
        XCTAssertFalse(managerSource.contains("Color.accentColor.opacity(0.18)"))
        XCTAssertFalse(managerSource.contains("return .orange.opacity(0.16)"))
        XCTAssertFalse(settingsSource.contains("Color.accentColor.opacity(0.16)"))
    }

    func testThreeColumnLayoutDefinesStableMiddleAndDetailWidths() {
        XCTAssertEqual(JingyanThreeColumnLayout.middleMinWidth, 280)
        XCTAssertEqual(JingyanThreeColumnLayout.middleIdealWidth, 340)
        XCTAssertEqual(JingyanThreeColumnLayout.middleMaxWidth, 430)
        XCTAssertEqual(JingyanThreeColumnLayout.detailMinWidth, 360)
    }

    private func source(named name: String) throws -> String {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sourceURL = packageRoot
            .appendingPathComponent("Sources")
            .appendingPathComponent("JingyanInstallerApp")
            .appendingPathComponent(name)
        return try String(contentsOf: sourceURL, encoding: .utf8)
    }
}
