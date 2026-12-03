import JingyanInstallerCore
import SwiftUI

@MainActor
struct UpdateSettingsView: View {
    @ObservedObject var model: UpdateViewModel
    var localizationBundle: Bundle = .main
    @AppStorage(JingyanAppLanguage.storageKey) private var language: JingyanAppLanguage = .system

    var body: some View {
        Form {
            Section {
                HStack {
                    Text(verbatim: localized("updates.current"))
                    Spacer()
                    Text(verbatim: model.currentVersion).textSelection(.enabled)
                }
                Toggle(localized("updates.automatic"), isOn: $model.automaticChecks)
                Text(verbatim: localized("updates.automatic.hint"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    ProgressView().controlSize(.small).frame(width: 16, height: 16)
                        .opacity(model.checking ? 1 : 0).accessibilityHidden(!model.checking)
                    Text(verbatim: localized(model.checking ? "updates.checking"
                                            : model.upToDate ? "updates.current.latest" : "updates.check.hint"))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button { Task { await model.check() } } label: {
                        Text(verbatim: localized("updates.check"))
                    }
                    .disabled(model.checking || model.downloadProgress != nil)
                }
                .frame(minHeight: 40)
                if let error = model.error {
                    Text(verbatim: errorText(error)).foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
            } header: { Text(verbatim: localized("settings.updates.title")) }
            if let release = model.release {
                Section {
                    Text(verbatim: String(format: localized("updates.available"), release.version.description))
                        .font(.headline)
                    Text(verbatim: release.notes).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: release.asset.name).font(.caption.monospaced()).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: localized(release.asset.digest == nil
                                            ? "updates.digest.unavailable" : "updates.digest.available"))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    ProgressView(value: model.downloadProgress ?? 0).frame(height: 16)
                        .opacity(model.downloadProgress == nil ? 0 : 1)
                        .accessibilityHidden(model.downloadProgress == nil)
                    if let progress = model.downloadProgress {
                        HStack {
                            Text(verbatim: String(format: localized("updates.progress"), Int(progress * 100)))
                            Spacer()
                            Button(localized("common.cancel"), action: model.cancelDownload)
                        }.frame(minHeight: 40)
                    } else if let url = model.downloadedURL {
                        Text(verbatim: url.path).font(.caption.monospaced()).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Spacer()
                            Button(localized("updates.open"), action: model.openDownload)
                        }.frame(minHeight: 40)
                    } else {
                        HStack {
                            Spacer()
                            Button { Task { await model.download() } } label: {
                                Text(verbatim: localized("updates.download"))
                            }
                            .disabled(model.checking)
                        }.frame(minHeight: 40)
                    }
                    Text(verbatim: localized("updates.install.hint"))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } header: { Text(verbatim: localized("updates.release")) }
            }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden)
        .background(JingyanSurfaceStyle.contentBackground)
    }

    private func localized(_ key: String) -> String { language.localized(key, bundle: localizationBundle) }

    private func errorText(_ error: ReleaseUpdateError) -> String {
        switch error {
        case .httpStatus(let status):
            return String(format: localized("updates.error.http"), status)
        case .invalidRelease: return localized("updates.error.release")
        case .missingAsset: return localized("updates.error.asset")
        case .unsafeURL: return localized("updates.error.url")
        case .network: return localized("updates.error.network")
        case .sizeMismatch: return localized("updates.error.size")
        case .digestMismatch: return localized("updates.error.digest")
        case .fileOperation: return localized("updates.error.file")
        }
    }
}
