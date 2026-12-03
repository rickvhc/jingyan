import JingyanInstallerCore
import SwiftUI

@MainActor
final class RepositoryBrowserModel: ObservableObject {
    @Published private(set) var result: PersonalLibraryBrowse?
    @Published private(set) var preview: PersonalLibraryEntry?
    @Published private(set) var busy = false
    @Published private(set) var importing = false
    @Published private(set) var error: Error?
    @Published private(set) var conflicts: ConflictRequest?
    @Published var selection: Set<String> = []
    let bridge: PersonalLibraryBridge

    struct ConflictRequest: Identifiable {
        let id = UUID()
        let source: PersonalLibraryBrowse
        let entries: [PersonalLibraryEntry]
        var collisions: [PersonalLibraryEntry] { entries.filter { $0.destinationHash != nil } }
    }

    init(bridge: PersonalLibraryBridge) { self.bridge = bridge }

    func browse(_ url: String) async {
        await perform {
            result = nil
            preview = nil
            selection = []
            result = try await bridge.call("browse", ["url": .string(url)])
        }
    }

    func inspect(_ entry: PersonalLibraryEntry) async {
        guard let result, result.packages.contains(where: { $0.path == entry.path }) else { return }
        await perform {
            preview = nil
            preview = try await bridge.call("preview", ["url": .string(result.url),
                "revision": .string(result.revision), "package": .string(entry.path)])
        }
    }

    func requestImport() async -> PersonalLibraryReceipt? {
        guard !busy, conflicts == nil, let result else { return nil }
        let entries = result.packages.filter { selection.contains($0.path) }
        guard !entries.isEmpty else { return nil }
        let request = ConflictRequest(source: result, entries: entries)
        if !request.collisions.isEmpty {
            conflicts = request
            return nil
        }
        return await importEntries(request, replacing: [])
    }

    func cancelConflict(_ request: ConflictRequest) {
        if conflicts?.id == request.id { conflicts = nil }
    }

    func confirmConflict(_ request: ConflictRequest, replacing: Set<String>) async -> PersonalLibraryReceipt? {
        guard conflicts?.id == request.id else { return nil }
        conflicts = nil
        return await importEntries(request, replacing: replacing)
    }

    private func importEntries(_ request: ConflictRequest, replacing: Set<String>) async -> PersonalLibraryReceipt? {
        let entries = request.entries.filter { $0.destinationHash == nil || replacing.contains($0.path) }
        guard !entries.isEmpty else { return nil }
        let hashes = entries.compactMap { entry in entry.destinationHash.map { (entry.name, $0) } }
        guard Set(hashes.map(\.0)).count == hashes.count else {
            error = PersonalLibraryFailure("import_conflict")
            return nil
        }
        var receipt: PersonalLibraryReceipt?
        await perform {
            importing = true
            defer { importing = false }
            receipt = try await bridge.call("import", [
                "url": .string(request.source.url), "revision": .string(request.source.revision),
                "packages": .strings(entries.map(\.path)), "overwrite": .map(Dictionary(uniqueKeysWithValues: hashes))
            ])
        }
        return receipt
    }

    private func perform(_ operation: () async throws -> Void) async {
        guard !busy, conflicts == nil, !Task.isCancelled else { return }
        busy = true
        error = nil
        defer { busy = false }
        do { try await operation() }
        catch is CancellationError { return }
        catch { self.error = error }
    }
}

struct RepositoryBrowserView: View {
    @StateObject private var model: RepositoryBrowserModel
    @State private var url = ""
    @State private var replacementChoices: [String: Bool] = [:]
    @AppStorage(JingyanAppLanguage.storageKey) private var language: JingyanAppLanguage = .system
    let availableForImport: Bool
    let onClose: () -> Void
    let onImported: (PersonalLibraryReceipt) async -> Void
    var localizationBundle: Bundle

    init(model: RepositoryBrowserModel, availableForImport: Bool, onClose: @escaping () -> Void,
         onImported: @escaping (PersonalLibraryReceipt) async -> Void, localizationBundle: Bundle = .main) {
        _model = StateObject(wrappedValue: model)
        self.availableForImport = availableForImport
        self.onClose = onClose
        self.onImported = onImported
        self.localizationBundle = localizationBundle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(localized("library.browse.title")).font(.title2.weight(.semibold))
            Text(localized("library.browse.hint")).foregroundStyle(.secondary)
            HStack {
                TextField(localized("library.remote.placeholder"), text: $url).textFieldStyle(.roundedBorder)
                Button(localized("library.browse.load")) {
                    let value = url.trimmingCharacters(in: .whitespacesAndNewlines)
                    Task { await model.browse(value) }
                }.disabled(url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.disabled(model.busy)
            HStack(spacing: 0) {
                list
                Divider()
                preview
            }.frame(height: 310)
            ScrollView {
                Text(status).frame(maxWidth: .infinity, alignment: .leading)
                    .font(.callout).foregroundStyle(.secondary)
            }.frame(height: 44)
            HStack {
                Button(localized("common.done"), action: onClose)
                    .keyboardShortcut(.cancelAction).disabled(model.importing)
                Spacer()
                Button(localized("library.browse.import")) {
                    Task { if let receipt = await model.requestImport() { await onImported(receipt) } }
                }.disabled(!availableForImport || model.selection.isEmpty || model.busy)
            }
        }
        .padding(24)
        .frame(width: 780)
        .interactiveDismissDisabled(model.importing)
        .sheet(item: Binding(get: { model.conflicts }, set: { _ in })) { request in
            conflictSheet(request).id(request.id)
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(model.result?.packages ?? []) { entry in
                    HStack(alignment: .top, spacing: 10) {
                        Toggle(entry.title, isOn: Binding(get: { model.selection.contains(entry.path) }, set: {
                            if $0 { model.selection.insert(entry.path) } else { model.selection.remove(entry.path) }
                        }))
                        .labelsHidden().toggleStyle(.checkbox).accessibilityLabel(entry.title)
                        Button {
                            Task { await model.inspect(entry) }
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.title).fontWeight(.medium).lineLimit(1)
                                Text(entry.type.uppercased()).font(.caption2)
                                Text(entry.summary).font(.caption).lineLimit(2)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }.padding(8)
                    .background(model.preview?.path == entry.path ? Color.accentColor.opacity(0.10) : .clear,
                                in: RoundedRectangle(cornerRadius: 6))
                }
            }.padding(.trailing, 8)
        }.frame(width: 280).disabled(model.busy)
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let entry = model.preview {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.title).font(.headline)
                        metadata("library.browse.source", model.result?.url ?? "")
                        metadata("library.browse.revision", entry.revision)
                        metadata("library.browse.author", entry.author.isEmpty
                            ? localized("library.browse.undeclared") : entry.author)
                        metadata("library.browse.license", entry.license.isEmpty
                            ? localized("library.browse.no_license") : entry.license)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14)
                        .textSelection(.enabled)
                }
                .frame(height: 101)
                Divider()
                let body = Self.markdownBody(entry.text ?? "")
                let limit = 64 * 1024
                ResourceMarkdownView(markdown: String(body.prefix(limit)), title: entry.title, linksEnabled: false)
                if body.count > limit {
                    Text(localized("library.browse.preview_truncated")).font(.caption).foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                }
            } else {
                Text(localized("library.browse.preview")).foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                Spacer()
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func metadata(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(localized(label)).fontWeight(.medium)
            Text(verbatim: value).foregroundStyle(.secondary)
        }.font(.caption)
    }

    private static func markdownBody(_ manifest: String) -> Substring {
        let normalized = manifest.replacingOccurrences(of: "\r\n", with: "\n")
        guard normalized.hasPrefix("---\n"), let closing = normalized.dropFirst(4).range(of: "\n---\n") else {
            return normalized[...]
        }
        return normalized[closing.upperBound...]
    }

    private var status: String {
        if let error = model.error {
            return RepositoryPresentation.error(error, language: language, bundle: localizationBundle)
        }
        if model.busy { return localized("repositories.busy") }
        if model.result?.packages.isEmpty == true { return localized("library.browse.empty") }
        if !availableForImport { return localized("library.browse.setup_needed") }
        if model.result?.packages.contains(where: { model.selection.contains($0.path) && $0.license.isEmpty }) == true {
            return localized("library.browse.no_license")
        }
        return ""
    }

    private func conflictSheet(_ request: RepositoryBrowserModel.ConflictRequest) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(localized("library.browse.conflict")).font(.title2.weight(.semibold))
            Text(localized("library.browse.conflict_hint"))
            ScrollView {
                ForEach(request.collisions) { entry in
                    Picker(entry.title, selection: Binding(get: { replacementChoices[entry.path] ?? false },
                                                            set: { replacementChoices[entry.path] = $0 })) {
                        Text(localized("library.browse.skip")).tag(false)
                        Text(localized("library.browse.replace")).tag(true)
                    }.padding(.vertical, 4)
                }
            }.frame(height: 160)
            HStack {
                Button(localized("repositories.not_now")) { model.cancelConflict(request) }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(localized("library.browse.import")) {
                    let choices = Set(replacementChoices.filter(\.value).keys)
                    Task {
                        if let receipt = await model.confirmConflict(request, replacing: choices) {
                            await onImported(receipt)
                        }
                    }
                }
            }
        }.padding(24).frame(width: 480)
            .interactiveDismissDisabled()
            .onAppear { replacementChoices = [:] }
    }

    private func localized(_ key: String) -> String { language.localized(key, bundle: localizationBundle) }
}
