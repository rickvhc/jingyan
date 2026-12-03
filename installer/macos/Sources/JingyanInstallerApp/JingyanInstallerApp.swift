import SwiftUI

extension Notification.Name {
    static let jingyanImportRequested = Notification.Name("Jingyan.importRequested")
    static let jingyanRefreshRequested = Notification.Name("Jingyan.refreshRequested")
    static let jingyanSettingsRequested = Notification.Name("Jingyan.settingsRequested")
    static let jingyanUpdatesRequested = Notification.Name("Jingyan.updatesRequested")
}

@main
struct JingyanApplication: App {
    @NSApplicationDelegateAdaptor(JingyanApplicationDelegate.self) private var appDelegate
    @StateObject private var navigation = JingyanManagerNavigation()
    @StateObject private var repositories = RepositoryViewModel()
    @StateObject private var updates = UpdateViewModel()
    @AppStorage(JingyanAppLanguage.storageKey)
    private var language: JingyanAppLanguage = .system
    @AppStorage("jingyan.installation.onboardingDismissed")
    private var onboardingDismissed = false

    var body: some Scene {
        Window(language.localized("menu.app_name"), id: "main") {
            JingyanAppRootView(navigation: navigation, repositories: repositories, updates: updates)
                .environment(\.locale, language.locale)
                .onChange(of: language) { value in
                    appDelegate.menuController.update(language: value)
                }
                .onReceive(NotificationCenter.default.publisher(for: .jingyanSettingsRequested)) { _ in
                    onboardingDismissed = true
                    navigation.showSettings()
                }
                .onReceive(NotificationCenter.default.publisher(for: .jingyanUpdatesRequested)) { _ in
                    onboardingDismissed = true
                    navigation.showSettings(section: .updates)
                    Task { await updates.check() }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1_180, height: 740)
    }
}
