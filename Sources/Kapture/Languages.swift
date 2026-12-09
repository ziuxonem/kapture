import Foundation
import Translation

/// The user's chosen source ("from") and target ("to") languages, kept in UserDefaults,
/// and the list of languages Apple's Translation framework supports.
enum Languages {
    /// Stored value of `from` that means "detect the language of the text".
    static let auto = ""

    private static let fromKey = "sourceLanguage"
    private static let toKey = "targetLanguage"

    /// Minimal identifier (like "ja" or "zh-TW"), or `auto`.
    static var from: String {
        get { UserDefaults.standard.string(forKey: fromKey) ?? auto }
        set { UserDefaults.standard.set(newValue, forKey: fromKey) }
    }

    /// Minimal identifier; English unless the user picked another language.
    static var to: String {
        get { UserDefaults.standard.string(forKey: toKey) ?? "en" }
        set { UserDefaults.standard.set(newValue, forKey: toKey) }
    }

    /// Display name in the user's own language, like "Japanese" or "Chinese (Taiwan)".
    static func name(_ id: String) -> String {
        if id == auto { return "Auto-detect" }
        return Locale.current.localizedString(forIdentifier: id) ?? id
    }

    /// True when two identifiers name the same language and script ("zh" and "zh-Hans" do;
    /// "zh-Hans" and "zh-Hant" don't). Regions are ignored: "en" matches "en-GB".
    static func same(_ a: String, _ b: String) -> Bool {
        let x = Locale.Language(identifier: Locale.Language(identifier: a).maximalIdentifier)
        let y = Locale.Language(identifier: Locale.Language(identifier: b).maximalIdentifier)
        return x.languageCode == y.languageCode && x.script == y.script
    }

    private static var cached: [String]?

    /// Minimal identifiers of the languages Translation supports, sorted by display name.
    /// Loaded once per launch.
    @MainActor
    static func supported() async -> [String] {
        if let cached { return cached }
        let languages = await LanguageAvailability().supportedLanguages
        let ids = Array(Set(languages.map(\.minimalIdentifier)))
            .sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
        cached = ids
        Log.write("translation supports \(ids.count) languages")
        return ids
    }
}
