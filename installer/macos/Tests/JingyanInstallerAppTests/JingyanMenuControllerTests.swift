import AppKit
import XCTest
@testable import JingyanInstallerApp

@MainActor
final class JingyanMenuControllerTests: XCTestCase {
    func testApplicationNameRepairsAttributedTitleWithoutReplacingTheMenu() async throws {
        let fixture = try MenuFixture()
        defer { fixture.restore() }
        fixture.controller.start(language: .english)
        let menu = try XCTUnwrap(NSApp.mainMenu)
        let application = try XCTUnwrap(menu.items.first)
        let font = NSFont.boldSystemFont(ofSize: 14)
        application.attributedTitle = NSAttributedString(string: "经验", attributes: [.font: font])
        application.title = "Jingyan"
        application.submenu?.title = "经验"
        XCTAssertEqual(application.title, "Jingyan", "The plain title alone does not reflect the displayed name")

        fixture.controller.update(language: .english)
        XCTAssertTrue(NSApp.mainMenu === menu)
        XCTAssertEqual(application.attributedTitle?.string, "Jingyan")
        XCTAssertEqual(application.submenu?.title, "Jingyan")
        XCTAssertEqual(application.attributedTitle?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont, font)

        application.attributedTitle = NSAttributedString(string: "经验", attributes: [.font: font])
        for _ in 0..<50 where application.attributedTitle?.string != "Jingyan" {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(application.attributedTitle?.string, "Jingyan")
        XCTAssertTrue(NSApp.mainMenu === menu)
    }

    func testMenusSwitchBetweenEnglishChineseAndSystemWithoutRelaunch() throws {
        let fixture = try MenuFixture()
        defer { fixture.restore() }
        let controller = fixture.controller
        controller.start(language: .english)
        XCTAssertEqual(topLevelTitles(), ["Jingyan", "File", "Edit", "View", "Library", "Window", "Help"])
        XCTAssertNotNil(item(with: "Quit Jingyan"))
        XCTAssertNotNil(item(with: "Settings…"))
        XCTAssertNotNil(item(with: "Copy"))
        XCTAssertNotNil(item(with: "Check for Updates…"))

        controller.update(language: .simplifiedChinese)
        XCTAssertEqual(topLevelTitles(), ["经验", "文件", "编辑", "显示", "资源库", "窗口", "帮助"])
        XCTAssertNotNil(item(with: "退出经验"))
        XCTAssertNotNil(item(with: "设置…"))
        XCTAssertNotNil(item(with: "复制"))
        XCTAssertNotNil(item(with: "检查更新…"))
        XCTAssertNil(item(with: "Copy"))

        controller.update(language: .english)
        XCTAssertNotNil(item(with: "Copy"))
        XCTAssertNil(item(with: "复制"))
        controller.update(language: .system)
        let expected = JingyanAppLanguage.system.localizationIdentifier() == "zh-Hans" ? "编辑" : "Edit"
        XCTAssertTrue(topLevelTitles().contains(expected))
    }

    func testMenuActionsPreserveRoutingAndKeyboardShortcuts() throws {
        let fixture = try MenuFixture()
        defer { fixture.restore() }
        fixture.controller.start(language: .english)
        var received: [Notification.Name] = []
        let names: [Notification.Name] = [.jingyanSettingsRequested, .jingyanImportRequested,
                                         .jingyanRefreshRequested, .jingyanUpdatesRequested]
        let observers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { notification in
                MainActor.assumeIsolated { received.append(notification.name) }
            }
        }
        defer { observers.forEach(NotificationCenter.default.removeObserver) }
        for (title, key, modifiers) in [
            ("Settings…", ",", NSEvent.ModifierFlags.command),
            ("Import ZIP", "i", [.command, .shift]),
            ("Refresh Library", "r", .command),
            ("Check for Updates…", "", []),
        ] {
            let command = try XCTUnwrap(item(with: title))
            XCTAssertEqual(command.keyEquivalent, key)
            XCTAssertEqual(command.keyEquivalentModifierMask, modifiers)
            XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(command.action), to: command.target, from: command))
        }
        XCTAssertEqual(received, names)
        let copy = try XCTUnwrap(item(with: "Copy"))
        XCTAssertEqual(copy.action, #selector(NSText.copy(_:)))
        XCTAssertNil(copy.target, "Editing commands must use the current responder chain")
        XCTAssertEqual(copy.keyEquivalent, "c")
        XCTAssertTrue(item(with: "Toggle Sidebar")?.target === fixture.controller)
        XCTAssertNotNil(NSApp.servicesMenu)
        XCTAssertNotNil(NSApp.windowsMenu)
        XCTAssertNotNil(NSApp.helpMenu)
    }

    func testViewCommandsKeepAppLanguageAndShortcutsDuringSystemValidation() throws {
        let fixture = try MenuFixture()
        defer { fixture.restore() }
        fixture.controller.start(language: .english)
        let sidebar = try XCTUnwrap(item(with: "Toggle Sidebar"))
        let fullScreen = try XCTUnwrap(item(with: "Toggle Full Screen"))
        XCTAssertTrue(sidebar.target === fixture.controller)
        XCTAssertTrue(fullScreen.target === fixture.controller)
        XCTAssertNotEqual(sidebar.action, #selector(NSSplitViewController.toggleSidebar(_:)))
        XCTAssertNotEqual(fullScreen.action, #selector(NSWindow.toggleFullScreen(_:)))
        sidebar.menu?.update()
        XCTAssertEqual(sidebar.title, "Toggle Sidebar")
        XCTAssertEqual(fullScreen.title, "Toggle Full Screen")
        XCTAssertEqual(sidebar.keyEquivalentModifierMask, [.command, .option])
        XCTAssertEqual(fullScreen.keyEquivalentModifierMask, [.command, .control])
    }

    func testSystemShortcutOverridesDoNotRebuildOpenMenus() async throws {
        let fixture = try MenuFixture()
        defer { fixture.restore() }
        fixture.controller.start(language: .english)
        let menu = NSApp.mainMenu
        let fullScreen = try XCTUnwrap(item(with: "Toggle Full Screen"))
        // System/user shortcut overrides must not be treated as structural menu corruption.
        fullScreen.keyEquivalentModifierMask = [.option]
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(NSApp.mainMenu === menu)
        XCTAssertTrue(item(with: "Toggle Full Screen") === fullScreen)
        XCTAssertEqual(fullScreen.keyEquivalentModifierMask, [.option])
    }

    func testFixtureRestoresThePreviousServicesTitleAndParent() throws {
        let original = try MenuFixture()
        defer { original.restore() }
        original.controller.start(language: .english)
        let services = try XCTUnwrap(NSApp.servicesMenu)
        let parent = try XCTUnwrap(item(with: "Services"))
        let fixture = try MenuFixture()
        fixture.controller.start(language: .simplifiedChinese)
        fixture.restore()
        XCTAssertTrue(NSApp.servicesMenu === services)
        XCTAssertTrue(parent.submenu === services)
        XCTAssertEqual(services.title, "Services")
    }

    func testSwiftUIMenuMutationsAreRepairedWithoutAnObserverLoop() async throws {
        let fixture = try MenuFixture()
        defer { fixture.restore() }
        fixture.controller.start(language: .simplifiedChinese)
        let oldMenu = try XCTUnwrap(NSApp.mainMenu)
        oldMenu.addItem(withTitle: "File", action: nil, keyEquivalent: "")
        for _ in 0..<100 where NSApp.mainMenu === oldMenu {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertFalse(NSApp.mainMenu === oldMenu)
        XCTAssertEqual(topLevelTitles(), ["经验", "文件", "编辑", "显示", "资源库", "窗口", "帮助"])
        let repaired = NSApp.mainMenu
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(NSApp.mainMenu === repaired, "Own menu updates must not trigger endless rebuilding")

        let unrelated = NSMenu(title: "Context menu")
        unrelated.addItem(withTitle: "Not part of main menu", action: nil, keyEquivalent: "")
        try await Task.sleep(nanoseconds: 30_000_000)
        XCTAssertTrue(NSApp.mainMenu === repaired)
    }

    func testFixedSubmenuCommandsAreRepairedWhileSystemEntriesRemainDynamic() async throws {
        let fixture = try MenuFixture()
        defer { fixture.restore() }
        fixture.controller.start(language: .simplifiedChinese)
        let copy = try XCTUnwrap(item(with: "复制"))
        copy.title = "Copy"
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertNotNil(item(with: "复制"))
        XCTAssertNil(item(with: "Copy"))

        let settings = try XCTUnwrap(item(with: "设置…"))
        settings.menu?.removeItem(settings)
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertNotNil(item(with: "设置…"))

        let menu = NSApp.mainMenu
        let services = try XCTUnwrap(NSApp.servicesMenu)
        services.addItem(withTitle: "External Service", action: nil, keyEquivalent: "")
        XCTAssertNotNil(item(with: "External Service"))
        NSApp.windowsMenu?.addItem(withTitle: "A Document Window", action: nil, keyEquivalent: "")
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(NSApp.mainMenu === menu)
        // AppKit can refresh service entries itself; the controller must preserve the system-owned menu.
        XCTAssertTrue(NSApp.servicesMenu === services)
        XCTAssertTrue(item(with: "服务")?.submenu === services)
        XCTAssertNotNil(item(with: "A Document Window"))
    }

    private func topLevelTitles() -> [String] {
        NSApp.mainMenu?.items.map(\.title) ?? []
    }

    private func item(with title: String) -> NSMenuItem? {
        item(with: title, in: NSApp.mainMenu)
    }

    private func item(with title: String, in menu: NSMenu?) -> NSMenuItem? {
        for item in menu?.items ?? [] {
            if item.title == title { return item }
            if let nested = self.item(with: title, in: item.submenu) { return nested }
        }
        return nil
    }
}

@MainActor
private final class MenuFixture {
    let controller: JingyanMenuController
    private let mainMenu: NSMenu?
    private let servicesMenu: NSMenu?
    private let servicesParent: NSMenuItem?
    private let servicesTitle: String?
    private let windowsMenu: NSMenu?
    private let helpMenu: NSMenu?

    init() throws {
        let app = NSApplication.shared
        mainMenu = app.mainMenu
        servicesMenu = app.servicesMenu
        servicesParent = app.servicesMenu?.supermenu?.items.first { $0.submenu === app.servicesMenu }
        servicesTitle = app.servicesMenu?.title
        windowsMenu = app.windowsMenu
        helpMenu = app.helpMenu
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let bundle = try XCTUnwrap(Bundle(url: root.appendingPathComponent("Resources")))
        controller = JingyanMenuController(bundle: bundle)
    }

    func restore() {
        controller.stop()
        if let servicesMenu, let servicesTitle {
            servicesMenu.supermenu?.items.first { $0.submenu === servicesMenu }?.submenu = nil
            servicesMenu.title = servicesTitle
            servicesParent?.submenu = servicesMenu
        }
        NSApp.mainMenu = mainMenu
        NSApp.servicesMenu = servicesMenu
        NSApp.windowsMenu = windowsMenu
        NSApp.helpMenu = helpMenu
    }
}
