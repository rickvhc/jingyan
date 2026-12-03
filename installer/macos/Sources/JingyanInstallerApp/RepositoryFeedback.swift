import SwiftUI

/// Nonmodal operation results remain reachable while the cached library stays on screen.
struct RepositoryFeedback: ViewModifier {
    @ObservedObject var model: RepositoryViewModel
    let show: Bool
    var localizationBundle: Bundle = .main
    @AppStorage(JingyanAppLanguage.storageKey) private var language: JingyanAppLanguage = .system

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottomLeading) {
            if show, model.error != nil || model.noticeKey != nil {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: model.error == nil ? "checkmark.circle" : "exclamationmark.triangle")
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 6) {
                        if let notice = model.noticeKey {
                            Text(verbatim: language.localized(notice, bundle: localizationBundle))
                        }
                        if let error = model.error {
                            Text(verbatim: RepositoryPresentation.error(error, language: language,
                                                                       bundle: localizationBundle))
                                .textSelection(.enabled)
                        }
                        if model.noticeKey == "repositories.migration.complete", let backup = model.backupURL {
                            Text(verbatim: backup.path).textSelection(.enabled)
                        }
                    }
                    Button { model.clearFeedback() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(Text("common.done"))
                }
                .font(.callout)
                .padding(16)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                .frame(maxWidth: 500, alignment: .leading)
                .padding(16)
            }
        }
    }
}
