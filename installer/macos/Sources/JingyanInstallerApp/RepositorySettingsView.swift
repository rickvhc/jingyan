import JingyanInstallerCore
import SwiftUI

struct RepositorySettingsView: View {
    @ObservedObject var model: RepositoryViewModel
    var localizationBundle: Bundle = .main
    @AppStorage(JingyanAppLanguage.storageKey) private var language: JingyanAppLanguage = .system
    @State private var remote = ""

    var body: some View {
        Form {
            Section {
                Text(localized("library.settings.introduction"))
                    .foregroundStyle(.secondary)
                if let state = model.snapshot, !state.setupNeeded, state.gitAvailable {
                    status(state)
                    remoteEditor
                    if !state.remote.approved, state.remote.fingerprint != nil {
                        HStack {
                            Text(localized("library.settings.approval_required"))
                            Spacer()
                            Button(localized("library.consent.approve")) { Task { await model.requestApproval() } }
                        }
                    }
                } else if let state = model.snapshot, state.setupNeeded || !state.gitAvailable {
                    HStack {
                        Text(localized(state.gitAvailable ? "library.setup.title" : "library.setup.git_title"))
                        Spacer()
                        Button(localized(state.gitAvailable ? "library.setup.open" : "library.setup.retry")) {
                            Task { await model.requestSetup() }
                        }
                    }
                } else if (model.error as? PersonalLibraryFailure)?.code == "unsupported_remote" {
                    remoteEditor
                }
            } header: { Text(localized("settings.repositories.title")) }
            if let state = model.snapshot, !state.setupNeeded, state.gitAvailable {
                Section {
                    policy("check_on_startup", value: state.policies.checkOnStartup)
                    policy("auto_update", value: state.policies.autoUpdate)
                        .disabled(!state.policies.checkOnStartup || state.remote.fingerprint == nil)
                    policy("auto_push", value: state.policies.autoPush)
                        .disabled(state.remote.fingerprint == nil)
                } header: { Text(localized("library.settings.sync")) }
            }
            Section {
                HStack {
                    Text(localized(model.busy ? "repositories.busy" : "repositories.ready"))
                    ProgressView().controlSize(.small).opacity(model.busy ? 1 : 0)
                    Spacer()
                    Button(localized("repositories.inspect")) { Task { await model.refresh() } }
                }
                if let state = model.snapshot, !state.setupNeeded, state.gitAvailable {
                    HStack {
                        Spacer()
                        Button(localized("library.settings.check_remote")) { Task { await model.checkRemote() } }
                        Button(localized("repositories.push")) { Task { await model.requestPush() } }
                    }
                    .disabled(state.remote.fingerprint == nil || state.status.branch == nil)
                    if state.legacyAvailable {
                        HStack {
                            Spacer()
                            Button(localized("repositories.migrate")) { Task { await model.requestMigration() } }
                        }
                    }
                }
                if let error = model.error {
                    Text(RepositoryPresentation.error(error, language: language, bundle: localizationBundle))
                        .foregroundStyle(.secondary).textSelection(.enabled)
                }
                if let notice = model.noticeKey { Text(localized(notice)) }
                if let backup = model.backupURL {
                    Text(localized("repositories.backup") + "\n" + backup.path).textSelection(.enabled)
                }
            }
        }
        .formStyle(.grouped)
        .disabled(model.controlsBlocked)
        .task { await model.refresh() }
        .onChange(of: model.snapshot?.remote.fetchUrls) { urls in
            remote = urls?.count == 1 ? urls?.first ?? "" : ""
        }
        .onAppear {
            remote = model.snapshot?.remote.fetchUrls.first ?? ""
        }
    }

    private var remoteEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("", text: $remote, prompt: Text(localized("library.remote.placeholder")))
                    .labelsHidden().textFieldStyle(.roundedBorder)
                    .accessibilityLabel(localized("library.remote.placeholder"))
                Button(localized("library.settings.connect")) {
                    let value = remote.trimmingCharacters(in: .whitespacesAndNewlines)
                    Task { await model.connect(value.isEmpty ? nil : value) }
                }
                .disabled(model.snapshot.map { ($0.remote.fetchUrls.first ?? "") ==
                    remote.trimmingCharacters(in: .whitespacesAndNewlines) } ?? false)
            }
            Text(localized("library.settings.remote")).font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(localized("library.settings.disconnect")) { model.requestDisconnect() }
                    .disabled(!model.remoteConnected)
            }
        }
    }

    @ViewBuilder
    private func status(_ state: PersonalLibrarySnapshot) -> some View {
        if state.remote.fetchUrls.isEmpty { Text(localized("repositories.offline")) }
        RepositoryDestinationDetails(fetch: state.remote.fetchUrls, push: state.remote.pushUrls,
                                     language: language, bundle: localizationBundle)
        LabeledContent(localized("repositories.branch"), value: state.status.branch ?? "—")
        Text(String(format: localized("repositories.status"), state.status.ahead, state.status.behind)
             + " · " + localized(state.status.dirty ? "repositories.dirty" : "repositories.clean"))
    }

    private func policy(_ key: String, value: Bool) -> some View {
        let label = localized("library.settings." + key)
        return HStack {
            Button(label) { Task { await model.configure(key, enabled: !value) } }
                .buttonStyle(.plain).accessibilityHidden(true)
            Spacer()
            Toggle(label, isOn: Binding(get: { value }, set: { enabled in
                Task { await model.configure(key, enabled: enabled) }
            })).labelsHidden().toggleStyle(.switch).accessibilityLabel(label)
        }
    }

    private func localized(_ key: String) -> String { language.localized(key, bundle: localizationBundle) }
}
