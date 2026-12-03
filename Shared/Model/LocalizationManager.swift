import Foundation
import SwiftUI

public struct LocaleMetadata: Codable, Identifiable, Hashable {
    public let code: String
    public let name: String
    public let nativeName: String
    public let defaultKeyLayout: String?

    public var id: String { code }
}

@MainActor
public final class LocalizationManager: ObservableObject {

    public static let shared = LocalizationManager()

    private static let userDefaultsKey = "DrumSoup.SelectedLanguage.v1"

    /// "auto" follows macOS system language; otherwise an explicit locale code like "de", "en", "es", "fr", ...
    @Published public var selectedLanguageCode: String = "auto" {
        didSet {
            UserDefaults.standard.set(selectedLanguageCode, forKey: Self.userDefaultsKey)
            recomputeActiveStrings()
        }
    }

    @Published public private(set) var availableLocales: [LocaleMetadata] = []
    @Published public private(set) var activeLocaleCode: String = "de"
    @Published public private(set) var strings: [String: String] = [:]

    private var catalogs: [String: [String: String]] = [:]
    private var metaByCode: [String: LocaleMetadata] = [:]

    public init() {
        loadAllBundledLocales()
        let saved = UserDefaults.standard.string(forKey: Self.userDefaultsKey) ?? "auto"
        self.selectedLanguageCode = saved
        recomputeActiveStrings()
    }

    /// Resolves the bundle containing Shared/Resources/Locales & KeyLayouts
    /// (works identically in Standalone App, AUv3 .appex inside DAWs, and XCTest).
    public static var resourceBundle: Bundle {
        let auBundle = Bundle(for: DrumSoupAudioUnit.self)
        if auBundle.url(forResource: "Locales", withExtension: nil) != nil {
            return auBundle
        }
        if Bundle.main.url(forResource: "Locales", withExtension: nil) != nil {
            return Bundle.main
        }
        return auBundle
    }

    public func loadAllBundledLocales() {
        var foundCatalogs: [String: [String: String]] = [:]
        var foundMeta: [String: LocaleMetadata] = [:]

        let bundle = Self.resourceBundle
        if let localesDir = bundle.url(forResource: "Locales", withExtension: nil),
           let files = try? FileManager.default.contentsOfDirectory(at: localesDir, includingPropertiesForKeys: nil) {
            for file in files where file.pathExtension.lowercased() == "json" {
                guard let data = try? Data(contentsOf: file),
                      let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    continue
                }
                let code = ((raw["_meta"] as? [String: Any])?["code"] as? String)
                    ?? file.deletingPathExtension().lastPathComponent
                let name = ((raw["_meta"] as? [String: Any])?["name"] as? String) ?? code.uppercased()
                let nativeName = ((raw["_meta"] as? [String: Any])?["nativeName"] as? String) ?? name
                let defaultLayout = (raw["_meta"] as? [String: Any])?["defaultKeyLayout"] as? String

                var table: [String: String] = [:]
                for (k, v) in raw where k != "_meta" {
                    if let s = v as? String {
                        table[k] = s
                    }
                }
                foundCatalogs[code] = table
                foundMeta[code] = LocaleMetadata(
                    code: code,
                    name: name,
                    nativeName: nativeName,
                    defaultKeyLayout: defaultLayout
                )
            }
        }

        catalogs = foundCatalogs
        metaByCode = foundMeta
        availableLocales = foundMeta.values.sorted { lhs, rhs in
            // Keep de / en first, then alphabetical by native name for any future community locales
            let order: [String: Int] = ["de": 0, "en": 1]
            let lOrd = order[lhs.code] ?? 10
            let rOrd = order[rhs.code] ?? 10
            if lOrd != rOrd { return lOrd < rOrd }
            return lhs.nativeName.localizedCaseInsensitiveCompare(rhs.nativeName) == .orderedAscending
        }
    }

    public func reloadLocales() {
        loadAllBundledLocales()
        recomputeActiveStrings()
    }

    public var activeLocaleMeta: LocaleMetadata? {
        metaByCode[activeLocaleCode]
    }

    private func resolveEffectiveCode() -> String {
        if selectedLanguageCode != "auto", catalogs[selectedLanguageCode] != nil {
            return selectedLanguageCode
        }
        // Match macOS preferred languages in priority order
        for pref in Locale.preferredLanguages {
            let short = String(pref.prefix(2)).lowercased()
            if catalogs[short] != nil {
                return short
            }
        }
        if catalogs["en"] != nil { return "en" }
        if catalogs["de"] != nil { return "de" }
        return catalogs.keys.sorted().first ?? "en"
    }

    private func recomputeActiveStrings() {
        let code = resolveEffectiveCode()
        activeLocaleCode = code
        // Merge fallback (en -> active) so partial community translations never show broken raw keys!
        var merged = catalogs["en"] ?? catalogs["de"] ?? [:]
        if let active = catalogs[code] {
            for (k, v) in active {
                merged[k] = v
            }
        }
        strings = merged
    }

    public func t(_ key: String) -> String {
        strings[key] ?? catalogs["en"]?[key] ?? catalogs["de"]?[key] ?? key
    }

    public func t(_ key: String, _ args: CVarArg...) -> String {
        let format = t(key)
        return String(format: format, arguments: args)
    }

    public func allKeys(forLocale code: String) -> Set<String> {
        Set(catalogs[code]?.keys ?? Dictionary<String, String>().keys)
    }
}
