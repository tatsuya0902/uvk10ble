import Foundation
import ObjectiveC.runtime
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

/// 拦截 Bundle.main.localizedString，使所有 SwiftUI Text/Label/Section/Button 与 L10n.tr 均可在真机和模拟器上实时切换语言
private final class K10LocalizedBundle: Bundle, @unchecked Sendable {
    override func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        let target = LocalizationManager.overrideBundle
        if let target, target !== self {
            return target.localizedString(forKey: key, value: value, table: tableName)
        }
        return super.localizedString(forKey: key, value: value, table: tableName)
    }
}

@MainActor
final class LocalizationManager: ObservableObject {
    static let shared = LocalizationManager()
    private static let key = "k10_app_language"
    private static var didInstallBundleHook = false

    @Published var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: Self.key)
            if language == .system {
                UserDefaults.standard.removeObject(forKey: "AppleLanguages")
            } else {
                UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages")
            }
        }
    }

    init() {
        Self.installBundleHookIfNeeded()
        let saved = UserDefaults.standard.string(forKey: Self.key) ?? AppLanguage.en.rawValue
        self.language = AppLanguage(rawValue: saved) ?? .en
    }

    private static func installBundleHookIfNeeded() {
        guard !didInstallBundleHook else { return }
        didInstallBundleHook = true
        object_setClass(Bundle.main, K10LocalizedBundle.self)
    }

    var locale: Locale {
        if language == .system {
            return Locale.autoupdatingCurrent
        }
        return Locale(identifier: language.rawValue)
    }

    nonisolated static var overrideBundle: Bundle? {
        let saved = UserDefaults.standard.string(forKey: key) ?? AppLanguage.en.rawValue
        guard saved != AppLanguage.system.rawValue else { return nil }
        if let path = Bundle.main.path(forResource: saved, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle
        }
        return nil
    }

    nonisolated static var currentBundle: Bundle {
        overrideBundle ?? Bundle.main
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
