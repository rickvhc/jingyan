import SwiftUI

enum JingyanManagerDestination: Equatable {
    case library
    case settings
}

enum JingyanSettingsSection: String, CaseIterable, Identifiable {
    case general
    case installation
    case repositories
    case updates

    var id: String { rawValue }

    var titleKey: LocalizedStringKey {
        switch self {
        case .general:
            return "settings.general.title"
        case .installation:
            return "settings.installation.title"
        case .repositories:
            return "settings.repositories.title"
        case .updates:
            return "settings.updates.title"
        }
    }

    var systemImage: String {
        switch self {
        case .general:
            return "gearshape"
        case .installation:
            return "shippingbox"
        case .repositories:
            return "externaldrive.connected.to.line.below"
        case .updates:
            return "arrow.down.circle"
        }
    }

    var localizationKey: String {
        switch self {
        case .general:
            return "settings.general.title"
        case .installation:
            return "settings.installation.title"
        case .repositories:
            return "settings.repositories.title"
        case .updates:
            return "settings.updates.title"
        }
    }
}

@MainActor
final class JingyanManagerNavigation: ObservableObject {
    @Published private(set) var destination: JingyanManagerDestination
    @Published var settingsSection: JingyanSettingsSection

    init(
        destination: JingyanManagerDestination = .library,
        settingsSection: JingyanSettingsSection = .general
    ) {
        self.destination = destination
        self.settingsSection = settingsSection
    }

    func showLibrary() {
        destination = .library
    }

    func showSettings(section: JingyanSettingsSection? = nil) {
        if let section {
            settingsSection = section
        }
        destination = .settings
    }
}
