import JingyanInstallerCore
import SwiftUI

enum JingyanLibraryAlert {
    case trash(JingyanTrashRequest)
    case failure(String)

    func title(language: JingyanAppLanguage, bundle: Bundle = .main) -> String {
        switch self {
        case .trash(let request):
            if request.documents.count == 1 {
                return language.localized("library.delete.title", bundle: bundle)
            }
            return String(
                format: language.localized("library.delete.multiple.title", bundle: bundle),
                request.documents.count
            )
        case .failure:
            return language.localized("common.error", bundle: bundle)
        }
    }

    func message(language: JingyanAppLanguage, bundle: Bundle = .main) -> String {
        switch self {
        case .trash(let request):
            let preview = request.documents.prefix(8)
            var lines = preview.map { document in
                let name = "\(document.title) (\(document.packageName))"
                    .split(whereSeparator: \.isNewline).joined(separator: " ")
                return "• " + (name.count > 120 ? String(name.prefix(120)) + "…" : name)
            }
            if request.documents.count > preview.count {
                lines.append(String(
                    format: language.localized("library.delete.more", bundle: bundle),
                    request.documents.count - preview.count
                ))
            }
            return String(
                format: language.localized("library.delete.selection.message", bundle: bundle),
                lines.joined(separator: "\n")
            )
        case .failure(let message):
            return message
        }
    }
}

struct JingyanLibraryAlerts: ViewModifier {
    @ObservedObject var viewModel: JingyanLibraryViewModel
    let enabled: Bool
    let localizationBundle: Bundle
    @AppStorage(JingyanAppLanguage.storageKey)
    private var language: JingyanAppLanguage = .system

    private var alert: JingyanLibraryAlert? {
        guard enabled else { return nil }
        if let request = viewModel.pendingTrash {
            return .trash(request)
        }
        return viewModel.localizedError(language: language, bundle: localizationBundle).map(JingyanLibraryAlert.failure)
    }

    func body(content: Content) -> some View {
        content.alert(
            Text(verbatim: alert?.title(language: language, bundle: localizationBundle) ?? ""),
            isPresented: Binding(
                get: { alert != nil },
                set: { presented in
                    if !presented {
                        viewModel.dismissTrash()
                        viewModel.clearError()
                    }
                }
            ),
            presenting: alert
        ) { alert in
            switch alert {
            case .trash(let request):
                Button(role: .cancel) {
                    viewModel.cancelTrash()
                } label: {
                    Text(verbatim: language.localized("common.cancel", bundle: localizationBundle))
                }
                Button(role: .destructive) {
                    // Defer until the confirmation closes so a filesystem error can present its own alert.
                    Task { @MainActor in
                        await viewModel.confirmTrash(request)
                    }
                } label: {
                    Text(verbatim: language.localized("library.delete", bundle: localizationBundle))
                }
            case .failure:
                Button {
                    viewModel.clearError()
                } label: {
                    Text(verbatim: language.localized("common.ok", bundle: localizationBundle))
                }
            }
        } message: { alert in
            Text(verbatim: alert.message(language: language, bundle: localizationBundle))
        }
    }
}
