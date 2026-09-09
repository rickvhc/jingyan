import Foundation

enum JingyanAppLanguage: String, CaseIterable, Identifiable {
    case system
    case simplifiedChinese = "zh-Hans"
    case english = "en"

    static let storageKey = "jingyan.ui.language"

    var id: String { rawValue }

    var locale: Locale {
        Locale(identifier: localizationIdentifier())
    }

    func localizationIdentifier(
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> String {
        switch self {
        case .simplifiedChinese:
            return "zh-Hans"
        case .english:
            return "en"
        case .system:
            for languageTag in preferredLanguages {
                let languageCode = Locale(identifier: languageTag)
                    .language.languageCode?.identifier
                if languageCode == "zh" {
                    return "zh-Hans"
                }
                if languageCode == "en" {
                    return "en"
                }
            }
            return "en"
        }
    }

    func localized(_ key: String, bundle: Bundle = .main) -> String {
        let language = localizationIdentifier()
        guard let localizationPath = bundle.path(
            forResource: language,
            ofType: "lproj"
        ), let localizationBundle = Bundle(path: localizationPath) else {
            return bundle.localizedString(forKey: key, value: key, table: nil)
        }
        return localizationBundle.localizedString(forKey: key, value: key, table: nil)
    }

    static var stored: JingyanAppLanguage {
        guard let rawValue = UserDefaults.standard.string(forKey: storageKey),
              let language = JingyanAppLanguage(rawValue: rawValue) else {
            return .system
        }
        return language
    }
}
