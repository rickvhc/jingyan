import Foundation
import JingyanInstallerCore

enum RepositoryPresentation {

    static func sourceName(_ source: JingyanSource, language: JingyanAppLanguage,
                           bundle: Bundle = .main) -> String {
        if source.repositoryID == "local" {
            let key = "settings.repositories.title"
            let title = language.localized(key, bundle: bundle)
            return title == key ? source.name : title
        }
        if source.id == "global" {
            let key = "library.settings.legacy"
            let title = language.localized(key, bundle: bundle)
            return title == key ? source.name : title
        }
        return source.name
    }

    static func error(_ error: Error, language: JingyanAppLanguage, bundle: Bundle = .main) -> String {
        if let failure = error as? PersonalLibraryFailure {
            let key: String
            switch failure.code {
            case "git_timeout": key = "repositories.error.timeout"
            case "git_failed": key = "repositories.error.git_failed"
            case "staged_changes": key = "repositories.error.index"
            case "stale_remote": key = "repositories.error.remote"
            case "approval_required": key = "repositories.error.consent"
            case "invalid_remote": key = "repositories.error.remote_invalid"
            case "migration_conflict": key = "repositories.error.conflict"
            case "invalid_config": key = "repositories.error.registry"
            case "unsafe_package", "unsafe_path": key = "repositories.error.unsafe"
            default: key = "library.error." + failure.code
            }
            let value = language.localized(key, bundle: bundle)
            return value == key ? language.localized("library.error.generic", bundle: bundle) : value
        }
        guard let error = error as? RepositoryError else { return error.localizedDescription }
        let key: String
        let detail: String
        switch error {
        case .readOnly(let value): key = "repositories.error.read_only"; detail = value
        case .unsafePath(let value): key = "repositories.error.unsafe"; detail = value
        }
        let message = language.localized(key, bundle: bundle)
        return detail.isEmpty ? message : message + "\n\n" + detail
    }
}
