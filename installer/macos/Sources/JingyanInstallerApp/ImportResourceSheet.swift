import JingyanInstallerCore
import SwiftUI

struct JingyanImportReplacementRequest: Equatable {
    let archiveURL: URL
    let source: JingyanSource
    let conflicts: [JingyanImportConflict]
}

enum JingyanImportAlert {
    case replacement(JingyanImportReplacementRequest)
    case failure(String)

    func title(language: JingyanAppLanguage, bundle: Bundle = .main) -> String {
        let key: String
        switch self {
        case .replacement:
            key = "library.import.replace.title"
        case .failure:
            key = "common.error"
        }
        return language.localized(key, bundle: bundle)
    }

    func message(language: JingyanAppLanguage, bundle: Bundle = .main) -> String {
        switch self {
        case .replacement(let request):
            let sourceName = request.source.kind == .global
                ? language.localized("library.sidebar.global", bundle: bundle)
                : request.source.name
            let packageNames = request.conflicts.map { "• \($0.packageName)" }.joined(separator: "\n")
            return String(
                format: language.localized("library.import.replace.message", bundle: bundle),
                sourceName,
                packageNames
            )
        case .failure(let details):
            return String(
                format: language.localized("library.import.error.message", bundle: bundle),
                details
            )
        }
    }
}

@MainActor
struct ImportResourceSheet: View {
    @ObservedObject var viewModel: JingyanLibraryViewModel
    let archiveURL: URL
    let onImported: () -> Void
    let localizationBundle: Bundle

    @Environment(\.dismiss) private var dismiss
    @AppStorage(JingyanAppLanguage.storageKey)
    private var language: JingyanAppLanguage = .system
    @State private var sourceID = ""

    init(
        viewModel: JingyanLibraryViewModel,
        archiveURL: URL,
        onImported: @escaping () -> Void,
        localizationBundle: Bundle = .main
    ) {
        self.viewModel = viewModel
        self.archiveURL = archiveURL
        self.onImported = onImported
        self.localizationBundle = localizationBundle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                Image(systemName: "doc.zipper")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: localized("library.import.title"))
                        .font(.title2.weight(.semibold))
                    Text(verbatim: localized("library.import.subtitle"))
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: localized("library.import.archive"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: "doc.zipper")
                        .foregroundStyle(.secondary)
                        .frame(width: 18)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: archiveURL.lastPathComponent)
                            .font(.headline)
                        Text(verbatim: archiveURL.path)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Picker(selection: $sourceID) {
                ForEach(viewModel.sources.filter(\.available)) { source in
                    Text(verbatim: sourceTitle(source)).tag(source.id)
                }
            } label: {
                Text(verbatim: localized("library.import.location"))
            }

            HStack {
                Spacer()
                Button(role: .cancel) {
                    viewModel.cancelImportReplacement()
                    dismiss()
                } label: {
                    Text(verbatim: localized("common.cancel"))
                }
                Button {
                    importArchive()
                } label: {
                    Text(verbatim: localized("library.import.action"))
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canImport)
            }
        }
        .padding(24)
        .frame(width: 500)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            sourceID = viewModel.preferredImportSource?.id ?? ""
        }
        .alert(
            Text(verbatim: importAlert?.title(language: language, bundle: localizationBundle) ?? ""),
            isPresented: Binding(
                get: { importAlert != nil },
                set: { presented in
                    if !presented {
                        viewModel.cancelImportReplacement()
                        viewModel.clearError()
                    }
                }
            ),
            presenting: importAlert
        ) { alert in
            switch alert {
            case .replacement(let request):
                Button(role: .cancel) {
                    viewModel.cancelImportReplacement()
                } label: {
                    Text(verbatim: localized("common.cancel"))
                }
                Button(role: .destructive) {
                    // Keep the presented snapshot after SwiftUI clears the alert binding.
                    // Retry after dismissal so changed files can present a fresh confirmation.
                    Task { @MainActor in
                        if viewModel.confirmImportReplacement(request) {
                            onImported()
                            dismiss()
                        }
                    }
                } label: {
                    Text(verbatim: localized("library.import.replace.action"))
                }
            case .failure:
                Button {
                    viewModel.clearError()
                } label: {
                    Text(verbatim: localized("common.ok"))
                }
            }
        } message: { alert in
            Text(verbatim: alert.message(language: language, bundle: localizationBundle))
        }
    }

    private var importAlert: JingyanImportAlert? {
        if let request = viewModel.pendingImportReplacement {
            return .replacement(request)
        }
        return viewModel.errorMessage.map(JingyanImportAlert.failure)
    }

    private var canImport: Bool {
        viewModel.sources.contains { $0.id == sourceID && $0.available }
    }

    private func importArchive() {
        guard let source = viewModel.sources.first(where: { $0.id == sourceID }) else {
            return
        }
        if viewModel.importArchive(from: archiveURL, to: source) {
            onImported()
            dismiss()
        }
    }

    private func sourceTitle(_ source: JingyanSource) -> String {
        source.kind == .global ? localized("library.sidebar.global") : source.name
    }

    private func localized(_ key: String) -> String {
        language.localized(key, bundle: localizationBundle)
    }
}
