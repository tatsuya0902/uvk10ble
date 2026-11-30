import Foundation
import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable {
    case system = "system"
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en     = "en"
    case fr     = "fr"
    case es     = "es"
    case ja     = "ja"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return L10n.tr("跟随系统")
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .en:     return "English"
        case .fr:     return "Français"
        case .es:     return "Español"
        case .ja:     return "日本語"
        }
    }
}

@MainActor
final class LocalizationManager: ObservableObject {
    static let shared = LocalizationManager()
    private static let key = "k10_app_language"

    @Published var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: Self.key)
        }
    }

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.key) ?? AppLanguage.en.rawValue
        self.language = AppLanguage(rawValue: saved) ?? .en
    }

    var locale: Locale {
        if language == .system {
            return Locale.autoupdatingCurrent
        }
        return Locale(identifier: language.rawValue)
    }

    nonisolated static var currentBundle: Bundle {
        let saved = UserDefaults.standard.string(forKey: key) ?? AppLanguage.en.rawValue
        if saved != AppLanguage.system.rawValue,
           let path = Bundle.main.path(forResource: saved, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle
        }
        return Bundle.main
    }
}

enum L10n {
    static func tr(_ key: String) -> String {
        LocalizationManager.currentBundle.localizedString(forKey: key, value: key, table: nil)
    }

    static func fmt(_ key: String, _ args: CVarArg...) -> String {
        let format = tr(key)
        return String(format: format, arguments: args)
    }
}
