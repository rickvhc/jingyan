import AppKit

/// Owns the native menu bar so all headings and commands follow the in-app language.
@MainActor
final class JingyanMenuController: NSObject, NSMenuItemValidation {
    private let bundle: Bundle
    private var language: JingyanAppLanguage = .system
    private var installedLanguage: String?
    private var ownedMenu: NSMenu?
    private var ownedSubmenus: [NSMenu] = []
    private var fixedItems: [FixedItem] = []
    private var observers: [NSObjectProtocol] = []
    private var applying = false
    private var repairScheduled = false
    private var started = false

    private struct FixedItem {
        let item: NSMenuItem
        let owner: NSMenu
        let title: String?
        let action: Selector?

        @MainActor var intact: Bool {
            item.menu === owner && (title == nil || item.title == title)
                && item.action == action
        }
    }

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    func start(language: JingyanAppLanguage) {
        self.language = language
        started = true
        if observers.isEmpty {
            let names = [
                NSMenu.didAddItemNotification, NSMenu.didRemoveItemNotification, NSMenu.didChangeItemNotification,
            ]
            observers = names.map { name in
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
                    [weak self] notification in
                    MainActor.assumeIsolated {
                        guard let menu = notification.object as? NSMenu,
                              let mainMenu = NSApp.mainMenu,
                              menu === mainMenu || menu.supermenu === mainMenu else { return }
                        self?.scheduleRepair()
                    }
                }
            }
        }
        repairIfNeeded()
    }

    func update(language: JingyanAppLanguage) {
        self.language = language
        guard started else { return }
        repairIfNeeded()
    }

    func stop() {
        started = false
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        ownedMenu = nil
        ownedSubmenus = []
        fixedItems = []
        installedLanguage = nil
    }

    private func scheduleRepair() {
        guard started, !applying, !repairScheduled else { return }
        repairScheduled = true
        // Let SwiftUI finish its mutation before replacing the menu, avoiding recursive updates.
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.repairScheduled = false
            self.repairIfNeeded()
        }
    }

    private var menuKeys: [String] {
        ["menu.app_name", "menu.file", "menu.edit", "menu.view", "menu.library", "menu.window", "menu.help"]
    }

    private func repairIfNeeded() {
        guard started, !applying else { return }
        applying = true
        defer { applying = false }
        synchronizeApplicationMenuName()
        let expectedTitles = menuKeys.map(text)
        let submenusChanged = zip(NSApp.mainMenu?.items ?? [], ownedSubmenus)
            .contains { $0.submenu !== $1 }
        guard NSApp.mainMenu !== ownedMenu
                || NSApp.mainMenu?.items.map(\.title) != expectedTitles
                || installedLanguage != language.localizationIdentifier()
                || submenusChanged || fixedItems.contains(where: { !$0.intact }) else { return }
        let mainMenu = NSMenu(title: text("menu.app_name"))
        fixedItems = []
        // AppKit retains its registered Services menu after initialization. Reuse that object
        // across language changes so the visible submenu keeps receiving system updates.
        let services = NSApp.servicesMenu ?? NSMenu(title: text("menu.services"))
        services.supermenu?.items.first(where: { $0.submenu === services })?.submenu = nil
        services.title = text("menu.services")
        let windows = windowMenu()
        let help = NSMenu(title: text("menu.help"))
        let submenus = [appMenu(services: services), fileMenu(), editMenu(), viewMenu(), libraryMenu(), windows, help]
        for (title, submenu) in zip(expectedTitles, submenus) {
            let item = mainMenu.addItem(withTitle: title, action: nil, keyEquivalent: "")
            item.submenu = submenu
        }
        ownedMenu = mainMenu
        ownedSubmenus = submenus
        installedLanguage = language.localizationIdentifier()
        NSApp.mainMenu = mainMenu
        NSApp.servicesMenu = services
        NSApp.windowsMenu = windows
        NSApp.helpMenu = help
        synchronizeApplicationMenuName(refreshNativeTitle: true)
    }

    private func synchronizeApplicationMenuName(refreshNativeTitle: Bool = false) {
        guard NSApp.mainMenu === ownedMenu, let item = ownedMenu?.items.first else { return }
        let title = text("menu.app_name")
        if item.title != title { item.title = title }
        // Update the rendered title as well as the plain string. AppKit can
        // retain the system-localized bold title when the application menu is installed.
        if let attributedTitle = item.attributedTitle,
           attributedTitle.length > 0, attributedTitle.string != title {
            item.attributedTitle = NSAttributedString(
                string: title, attributes: attributedTitle.attributes(at: 0, effectiveRange: nil)
            )
        }
        if let submenu = item.submenu, refreshNativeTitle || submenu.title != title {
            // Installing the first submenu gives it the bundle's display name in the native
            // menu bar, without necessarily changing its title property. An equal assignment
            // is a no-op, so invalidate it once after installation, within this guarded update.
            if refreshNativeTitle, submenu.title == title { submenu.title = "" }
            submenu.title = title
        }
    }

    private func appMenu(services: NSMenu) -> NSMenu {
        let menu = NSMenu(title: text("menu.app_name"))
        add("menu.about", to: menu, action: #selector(showAbout(_:)), target: self, appName: true)
        menu.addItem(.separator())
        let settings = command(text("settings.title") + "…", action: #selector(showSettings(_:)), key: ",")
        settings.target = self
        append(settings, to: menu)
        add("menu.check_updates", to: menu, action: #selector(checkUpdates(_:)), target: self)
        menu.addItem(.separator())
        let servicesItem = NSMenuItem(title: services.title, action: nil, keyEquivalent: "")
        servicesItem.submenu = services
        append(servicesItem, to: menu)
        menu.addItem(.separator())
        add("menu.hide", to: menu, action: #selector(NSApplication.hide(_:)), key: "h", target: NSApp,
            appName: true)
        add("menu.hide_others", to: menu, action: #selector(NSApplication.hideOtherApplications(_:)),
            key: "h", modifiers: [.command, .option], target: NSApp)
        add("menu.show_all", to: menu, action: #selector(NSApplication.unhideAllApplications(_:)), target: NSApp)
        menu.addItem(.separator())
        add("menu.quit", to: menu, action: #selector(NSApplication.terminate(_:)), key: "q", target: NSApp,
            appName: true)
        return menu
    }

    private func fileMenu() -> NSMenu {
        let menu = NSMenu(title: text("menu.file"))
        add("library.import", to: menu, action: #selector(importResources(_:)), key: "i",
            modifiers: [.command, .shift], target: self)
        menu.addItem(.separator())
        add("menu.close_window", to: menu, action: #selector(NSWindow.performClose(_:)), key: "w")
        return menu
    }

    private func editMenu() -> NSMenu {
        let menu = NSMenu(title: text("menu.edit"))
        add("menu.undo", to: menu, action: Selector(("undo:")), key: "z")
        add("menu.redo", to: menu, action: Selector(("redo:")), key: "z", modifiers: [.command, .shift])
        menu.addItem(.separator())
        add("menu.cut", to: menu, action: #selector(NSText.cut(_:)), key: "x")
        add("menu.copy", to: menu, action: #selector(NSText.copy(_:)), key: "c")
        add("menu.paste", to: menu, action: #selector(NSText.paste(_:)), key: "v")
        add("menu.delete", to: menu, action: #selector(NSText.delete(_:)))
        add("menu.select_all", to: menu, action: #selector(NSStandardKeyBindingResponding.selectAll(_:)), key: "a")
        return menu
    }

    private func viewMenu() -> NSMenu {
        let menu = NSMenu(title: text("menu.view"))
        // Forward through app-owned actions so AppKit does not replace these labels with the OS language
        // while the user is opening the menu.
        add("menu.toggle_sidebar", to: menu, action: #selector(toggleAppSidebar(_:)), key: "s",
            modifiers: [.command, .option], target: self)
        add("menu.toggle_full_screen", to: menu, action: #selector(toggleAppFullScreen(_:)), key: "f",
            modifiers: [.command, .control], target: self)
        return menu
    }

    private func libraryMenu() -> NSMenu {
        let menu = NSMenu(title: text("menu.library"))
        add("library.refresh", to: menu, action: #selector(refreshLibrary(_:)), key: "r", target: self)
        return menu
    }

    private func windowMenu() -> NSMenu {
        let menu = NSMenu(title: text("menu.window"))
        add("menu.minimize", to: menu, action: #selector(NSWindow.miniaturize(_:)), key: "m")
        add("menu.zoom", to: menu, action: #selector(NSWindow.performZoom(_:)))
        menu.addItem(.separator())
        add("menu.bring_all_front", to: menu, action: #selector(NSApplication.arrangeInFront(_:)), target: NSApp)
        return menu
    }

    private func add(
        _ key: String, to menu: NSMenu, action: Selector, key shortcut: String = "",
        modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = nil, appName: Bool = false
    ) {
        let title = appName ? String(format: text(key), text("menu.app_name")) : text(key)
        let item = command(title, action: action, key: shortcut, modifiers: modifiers)
        item.target = target
        append(item, to: menu)
    }

    private func append(_ item: NSMenuItem, to menu: NSMenu) {
        menu.addItem(item)
        // UndoManager may supply an operation-specific title while validating an Edit menu.
        // Shortcut overrides belong to AppKit/the user and must not trigger menu replacement.
        let dynamicTitle = item.action == Selector(("undo:")) || item.action == Selector(("redo:"))
        fixedItems.append(FixedItem(
            item: item, owner: menu, title: dynamicTitle ? nil : item.title, action: item.action
        ))
    }

    private func command(
        _ title: String, action: Selector, key: String = "", modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = key.isEmpty ? [] : modifiers
        return item
    }

    private func text(_ key: String) -> String {
        language.localized(key, bundle: bundle)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(toggleAppSidebar(_:)):
            return NSApp.target(forAction: #selector(NSSplitViewController.toggleSidebar(_:))) != nil
        case #selector(toggleAppFullScreen(_:)):
            return NSApp.target(forAction: #selector(NSWindow.toggleFullScreen(_:))) != nil
        default:
            return true
        }
    }

    @objc private func toggleAppSidebar(_ sender: Any?) {
        NSApp.sendAction(#selector(NSSplitViewController.toggleSidebar(_:)), to: nil, from: sender)
    }

    @objc private func toggleAppFullScreen(_ sender: Any?) {
        NSApp.sendAction(#selector(NSWindow.toggleFullScreen(_:)), to: nil, from: sender)
    }

    @objc private func showAbout(_ sender: Any?) {
        NSApp.orderFrontStandardAboutPanel(options: [.applicationName: text("menu.app_name")])
    }

    @objc private func showSettings(_ sender: Any?) {
        NotificationCenter.default.post(name: .jingyanSettingsRequested, object: self)
    }

    @objc private func checkUpdates(_ sender: Any?) {
        NotificationCenter.default.post(name: .jingyanUpdatesRequested, object: self)
    }

    @objc private func importResources(_ sender: Any?) {
        NotificationCenter.default.post(name: .jingyanImportRequested, object: self)
    }

    @objc private func refreshLibrary(_ sender: Any?) {
        NotificationCenter.default.post(name: .jingyanRefreshRequested, object: self)
    }
}

@MainActor
final class JingyanApplicationDelegate: NSObject, NSApplicationDelegate {
    let menuController = JingyanMenuController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuController.start(language: .stored)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        menuController.start(language: .stored)
    }

    func applicationWillTerminate(_ notification: Notification) {
        menuController.stop()
    }
}
