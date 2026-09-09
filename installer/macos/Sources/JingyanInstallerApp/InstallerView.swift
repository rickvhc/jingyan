import JingyanInstallerCore
import SwiftUI

enum InstallerPresentation {
    case onboarding
    case settings
}

@MainActor
struct InstallerView: View {
    @StateObject private var viewModel: InstallerViewModel
    @AppStorage(JingyanAppLanguage.storageKey)
    private var language: JingyanAppLanguage = .system
    let presentation: InstallerPresentation

    init(presentation: InstallerPresentation = .onboarding) {
        _viewModel = StateObject(wrappedValue: InstallerViewModel())
        self.presentation = presentation
    }

    init(
        viewModel: InstallerViewModel,
        presentation: InstallerPresentation = .onboarding
    ) {
        _viewModel = StateObject(wrappedValue: viewModel)
        self.presentation = presentation
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if presentation == .onboarding {
                header
            } else {
                settingsIntroduction
            }
            Divider()
            runtimeSummary
            targetList
            languageNote
            resultArea
            Spacer(minLength: 0)
            actionBar
        }
        .padding(28)
        .frame(
            minWidth: presentation == .onboarding ? 660 : nil,
            maxWidth: .infinity,
            minHeight: presentation == .onboarding ? 600 : nil,
            maxHeight: .infinity,
            alignment: .topLeading
        )
        .onAppear { viewModel.refresh() }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "star.square.fill")
                .font(.system(size: 38))
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("app.title")
                    .font(.title.bold())
                Text("app.subtitle")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var settingsIntroduction: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("settings.installation.title")
                .font(.title2.bold())
            Text("settings.installation.description")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var runtimeSummary: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("runtime.bundled", systemImage: "shippingbox.fill")
                    .font(.headline)
                Spacer()
                Text(viewModel.sourceHash)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                stateBadge(viewModel.preview?.libraryState ?? .missing)
            }
            Text("runtime.destination")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var targetList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("targets.title")
                .font(.headline)
            ForEach(AgentKind.allCases, id: \.self) { agent in
                agentRow(agent)
            }
        }
    }

    private func agentRow(_ agent: AgentKind) -> some View {
        let state = viewModel.state(for: agent)
        return HStack(alignment: .top, spacing: 12) {
            Toggle(
                isOn: Binding(
                    get: { viewModel.selectedAgents.contains(agent) },
                    set: { selected in
                        if selected {
                            viewModel.selectedAgents.insert(agent)
                        } else {
                            viewModel.selectedAgents.remove(agent)
                        }
                    }
                )
            ) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(agent.displayName)
                        .fontWeight(.medium)
                    Text(viewModel.relativeRoot(for: agent))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    if let detail = viewModel.stateDetail(state) {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .toggleStyle(.checkbox)
            .disabled(viewModel.isWorking)
            .accessibilityLabel(
                Text("\(agent.displayName), \(viewModel.stateLabel(state))")
            )
            Spacer()
            stateBadge(state)
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
    }

    private var languageNote: some View {
        Label("language.note", systemImage: "character.bubble")
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var resultArea: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let error = viewModel.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .accessibilityLabel(Text("error.accessibility \(error)"))
            }
            if !viewModel.outcomes.isEmpty {
                Text("results.title")
                    .font(.headline)
                ForEach(viewModel.outcomes, id: \.target) { outcome in
                    VStack(alignment: .leading, spacing: 2) {
                        Label(
                            "\(viewModel.outcomeLabel(outcome)): \(outcome.target.path)",
                            systemImage: "checkmark.circle.fill"
                        )
                        if let backup = outcome.backup {
                            Text("\(language.localized("result.backup")) \(backup.path)")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .textSelection(.enabled)
                }
            }
        }
    }

    private var actionBar: some View {
        HStack {
            Button("button.reveal", action: viewModel.revealInstallation)
                .disabled(!viewModel.libraryURL.isDirectory)
            Spacer()
            if viewModel.isWorking {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel(Text("progress.installing"))
            }
            Button(viewModel.hasUpdate ? "button.update" : "button.install") {
                viewModel.install()
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(!viewModel.canInstall)
        }
    }

    private func stateBadge(_ state: TargetState) -> some View {
        Label(viewModel.stateLabel(state), systemImage: viewModel.stateSymbol(state))
            .font(.caption.weight(.medium))
            .foregroundStyle(stateColor(state))
            .accessibilityLabel(Text(viewModel.stateLabel(state)))
    }

    private func stateColor(_ state: TargetState) -> Color {
        switch state {
        case .current:
            return .green
        case .updateAvailable:
            return .orange
        case .conflict:
            return .red
        case .missing:
            return .secondary
        }
    }
}

private extension URL {
    var isDirectory: Bool {
        (try? resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }
}
