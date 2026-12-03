import AppKit
import JingyanInstallerCore
import SwiftUI

struct RepositoryDestinationDetails: View {
    let fetch: [String]
    let push: [String]
    let language: JingyanAppLanguage
    let bundle: Bundle

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !fetch.isEmpty {
                Text(language.localized("library.settings.fetch", bundle: bundle))
                    .font(.caption).foregroundStyle(.secondary)
                Text(fetch.joined(separator: "\n")).textSelection(.enabled)
            }
            if !push.isEmpty {
                Text(language.localized("library.settings.push", bundle: bundle))
                    .font(.caption).foregroundStyle(.secondary)
                Text(push.joined(separator: "\n")).textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct RepositorySheets: ViewModifier {
    @ObservedObject var model: RepositoryViewModel
    let enabled: Bool
    var localizationBundle: Bundle = .main
    @State private var presented: RepositoryConsent?

    func body(content: Content) -> some View {
        content
            .sheet(item: $presented, onDismiss: synchronize) { request in
                RepositoryConsentSheet(request: request, model: model, localizationBundle: localizationBundle)
            }
            .onChange(of: model.consent?.id) { _ in synchronize() }
            .onChange(of: enabled) { _ in synchronize() }
            .onAppear(perform: synchronize)
    }

    private func synchronize() {
        let next = enabled ? model.consent : nil
        if next?.id != presented?.id { presented = next }
    }
}

struct RepositoryConsentSheet: View {
    let request: RepositoryConsent
    @ObservedObject var model: RepositoryViewModel
    let localizationBundle: Bundle
    @AppStorage(JingyanAppLanguage.storageKey) private var language: JingyanAppLanguage = .system
    @State private var url = ""
    @State private var remember = false
    @State private var selected: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(localized(title)).font(.title2.weight(.semibold))
            switch request.choice {
            case .setup: setup
            case .missingGit: missingGit
            case .disconnect: disconnect
            case .authorize(let state, let update, let upload): approval(state, update: update, upload: upload)
            case .update(let state): update(state)
            case .push(let preview, let allowRemember): push(preview, allowRemember: allowRemember)
            case .migration(let migration): migrate(migration)
            }
            if let error = model.error {
                Text(RepositoryPresentation.error(error, language: language, bundle: localizationBundle))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .frame(width: 520)
        .interactiveDismissDisabled()
    }

    private var title: String {
        switch request.choice {
        case .setup: "library.setup.title"
        case .missingGit: "library.setup.git_title"
        case .disconnect: "library.disconnect.title"
        case .authorize: "library.consent.title"
        case .update: "library.update.title"
        case .push: "repositories.push.title"
        case .migration: "repositories.migration.title"
        }
    }

    private var setup: some View {
        Group {
            Text(localized("library.setup.hint"))
            TextField(localized("library.remote.placeholder"), text: $url).textFieldStyle(.roundedBorder)
            HStack {
                cancel
                if model.busy { ProgressView().controlSize(.small) }
                Spacer()
                Button(localized("library.setup.local")) { Task { await model.setup(request, url: nil) } }
                Button(localized("library.setup.clone")) {
                    let value = url.trimmingCharacters(in: .whitespacesAndNewlines)
                    Task { await model.setup(request, url: value) }
                }
                .disabled(url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.disabled(model.busy)
        }
    }

    private var disconnect: some View {
        Group {
            Text(localized("library.disconnect.hint"))
                .fixedSize(horizontal: false, vertical: true)
            Text("git remote rm origin").font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
            HStack {
                Button(localized("common.cancel")) { model.cancel(request) }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(localized("library.disconnect.confirm")) { Task { await model.disconnect(request) } }
            }
            .disabled(model.busy)
        }
    }

    private var missingGit: some View {
        Group {
            Text(localized("library.setup.git_hint"))
            HStack {
                cancel
                Spacer()
                Button(localized("library.setup.exit")) { NSApplication.shared.terminate(nil) }
                Button(localized("library.setup.retry")) {
                    model.cancel(request)
                    Task { await model.requestSetup() }
                }
            }
        }
    }

    private func approval(_ state: PersonalLibrarySnapshot, update: Bool, upload: Bool) -> some View {
        Group {
            destinations(state.remote.fetchUrls, state.remote.pushUrls)
            Text(localized(upload ? "library.upload.future" : update ? "library.update.hint" : "library.consent.hint"))
            LabeledContent(localized("repositories.branch"), value: state.status.branch ?? "—")
            Text(localized(state.status.dirty ? "repositories.dirty" : "repositories.clean"))
            Text(String(format: localized("repositories.push.count"), state.status.pendingCommits.count))
            HStack {
                cancel
                Spacer()
                Button(localized("library.consent.approve")) { Task { await model.authorize(request) } }
            }
        }
    }

    private func update(_ state: PersonalLibrarySnapshot) -> some View {
        Group {
            destinations(state.remote.fetchUrls, [])
            Text(String(format: localized("library.update.count"), state.status.behind))
            Text(localized("library.update.hint"))
            HStack {
                cancel
                Spacer()
                Button(localized("library.update.apply")) { Task { await model.update(request) } }
            }
        }
    }

    private func push(_ preview: PersonalLibraryPushPreview, allowRemember: Bool) -> some View {
        Group {
            destinations(preview.fetchUrls, preview.pushUrls)
            LabeledContent(localized("repositories.branch"), value: preview.branch)
            Text(localized("repositories.privacy"))
            Text(String(format: localized("repositories.push.count"), preview.pendingCommits.count))
            ScrollView {
                Text(preview.pendingCommits.joined(separator: "\n")).font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 70)
            if allowRemember { Toggle(localized("repositories.push.remember"), isOn: $remember) }
            HStack {
                cancel
                Spacer()
                Button(localized("repositories.push")) { Task { await model.push(request, remember: remember) } }
            }
        }
    }

    private func migrate(_ migration: PersonalLibraryMigration) -> some View {
        Group {
            Text(localized("library.migration.hint"))
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    if migration.packages.isEmpty { Text(localized("repositories.migration.empty")) }
                    ForEach(migration.packages) { item in
                        Toggle(item.name, isOn: Binding(get: { selected.contains(item.name) }, set: {
                            if $0 { selected.insert(item.name) } else { selected.remove(item.name) }
                        })).disabled(item.conflict)
                        if item.conflict {
                            Text(localized("repositories.migration.conflict")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 145)
            HStack {
                cancel
                Spacer()
                Button(localized("repositories.migrate")) { Task { await model.migrate(request, selected: selected) } }
                    .disabled(selected.isEmpty)
            }
        }
    }

    private var cancel: some View {
        Button(localized("repositories.not_now")) { model.cancel(request) }.keyboardShortcut(.cancelAction)
    }

    private func destinations(_ fetch: [String], _ push: [String]) -> some View {
        ScrollView {
            RepositoryDestinationDetails(fetch: fetch, push: push, language: language, bundle: localizationBundle)
        }.frame(maxHeight: 120)
    }

    private func localized(_ key: String) -> String { language.localized(key, bundle: localizationBundle) }
}
