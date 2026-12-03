import SwiftUI

@MainActor
struct JingyanAppRootView: View {
    @StateObject private var installerViewModel = InstallerViewModel()
    @ObservedObject var navigation: JingyanManagerNavigation
    @ObservedObject var repositories: RepositoryViewModel
    @ObservedObject var updates: UpdateViewModel
    @StateObject private var libraryViewModel: JingyanLibraryViewModel
    @AppStorage("jingyan.installation.onboardingDismissed")
    private var onboardingDismissed = false
    @AppStorage(JingyanAppLanguage.storageKey)
    private var language: JingyanAppLanguage = .system

    init(navigation: JingyanManagerNavigation, repositories: RepositoryViewModel, updates: UpdateViewModel) {
        self.navigation = navigation
        self.repositories = repositories
        self.updates = updates
        _libraryViewModel = StateObject(wrappedValue: JingyanLibraryViewModel(repositories: repositories))
    }

    var body: some View {
        Group {
            if !installerViewModel.hasRefreshed {
                ProgressView("app.loading")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(JingyanWindowBackground())
            } else if !installerViewModel.hasInstalledAgent, !onboardingDismissed {
                InstallationWelcomeView(
                    viewModel: installerViewModel,
                    continueWithoutInstalling: { onboardingDismissed = true }
                )
            } else {
                JingyanManagerView(viewModel: libraryViewModel, navigation: navigation,
                                   repositories: repositories, updates: updates)
            }
        }
        .environment(\.locale, language.locale)
        .background(JingyanWindowChromeInstaller())
        .onAppear {
            installerViewModel.refresh()
        }
        .task {
            repositories.contentChanged = { [weak library = libraryViewModel] in await library?.refresh() }
            // Show filesystem-only local content before initialization or startup network work.
            await libraryViewModel.refresh()
            await repositories.startup()
        }
        .task { await updates.startup() }
    }
}

private struct InstallationWelcomeView: View {
    @ObservedObject var viewModel: InstallerViewModel
    let continueWithoutInstalling: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            InstallerView(viewModel: viewModel)
            Divider()
            HStack {
                Text("onboarding.install_hint")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("onboarding.manage_first", action: continueWithoutInstalling)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 14)
            .background(.bar)
        }
        .background(JingyanWindowBackground())
    }
}
