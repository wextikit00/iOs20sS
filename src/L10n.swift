import Foundation

enum AppLanguage: String, CaseIterable {
    case system
    case ru
    case uk
    case en
    case pl
    case de
    case fr

    var title: String {
        switch self {
        case .system: return L10n.tr("lang.system")
        case .ru: return "Русский"
        case .uk: return "Українська"
        case .en: return "English"
        case .pl: return "Polski"
        case .de: return "Deutsch"
        case .fr: return "Français"
        }
    }
}

enum L10n {
    private static let defaultsKey = "AppLanguage"
    private static var cachedSelection: AppLanguage?
    private static var cachedBundle: Bundle?

    static var selectedLanguage: AppLanguage {
        get {
            if let cached = cachedSelection { return cached }
            let raw = UserDefaults.standard.string(forKey: defaultsKey) ?? "system"
            let lang = AppLanguage(rawValue: raw) ?? .system
            cachedSelection = lang
            return lang
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey)
            cachedSelection = newValue
            cachedBundle = loadBundle(for: resolvedCode(for: newValue))
        }
    }

    static var resolvedCode: String {
        resolvedCode(for: selectedLanguage)
    }

    static var locale: Locale {
        switch resolvedCode {
        case "ru": return Locale(identifier: "ru_RU")
        case "uk": return Locale(identifier: "uk_UA")
        case "pl": return Locale(identifier: "pl_PL")
        case "de": return Locale(identifier: "de_DE")
        case "fr": return Locale(identifier: "fr_FR")
        default: return Locale(identifier: "en_US")
        }
    }

    private static func resolvedCode(for selection: AppLanguage) -> String {
        switch selection {
        case .ru, .uk, .en, .pl, .de, .fr:
            return selection.rawValue
        case .system:
            let preferred = (Locale.preferredLanguages.first ?? "en").lowercased()
            for code in ["ru", "uk", "pl", "de", "fr"] where preferred.hasPrefix(code) {
                return code
            }
            return "en"
        }
    }

    private static func loadBundle(for code: String) -> Bundle {
        if let path = Bundle.main.path(forResource: code, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle
        }
        if let path = Bundle.main.path(forResource: "en", ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle
        }
        return Bundle.main
    }

    private static var activeBundle: Bundle {
        if let cached = cachedBundle { return cached }
        let bundle = loadBundle(for: resolvedCode)
        cachedBundle = bundle
        return bundle
    }

    static func tr(_ key: String) -> String {
        activeBundle.localizedString(forKey: key, value: key, table: nil)
    }

    static func fmt(_ key: String, _ args: CVarArg...) -> String {
        String(format: tr(key), locale: locale, arguments: args)
    }
}
