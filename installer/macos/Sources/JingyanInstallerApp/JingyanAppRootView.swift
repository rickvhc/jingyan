import SwiftUI

@MainActor
struct JingyanAppRootView: View {
    @StateObject private var installerViewModel = InstallerViewModel()
    @ObservedObject var navigation: JingyanManagerNavigation
    @AppStorage("jingyan.installation.onboardingDismissed")
    private var onboardingDismissed = false
    @AppStorage(JingyanAppLanguage.storageKey)
    private var language: JingyanAppLanguage = .system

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
                JingyanManagerView(navigation: navigation)
            }
        }
        .environment(\.locale, language.locale)
        .background(JingyanWindowChromeInstaller())
        .onAppear {
            installerViewModel.refresh()
        }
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
