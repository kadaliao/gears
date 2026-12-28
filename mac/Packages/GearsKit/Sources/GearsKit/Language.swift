import Foundation

public enum Language {
    /// Follows the language macOS picked for this app, so a per-app choice in System Settings counts.
    public static let isChinese: Bool = {
        let picked = Bundle.main.preferredLocalizations.first ?? "en"
        return picked.hasPrefix("zh")
    }()
}

public func L(_ zh: String, _ en: String) -> String {
    Language.isChinese ? zh : en
}

/// A text from the catalog, which has both languages.
public struct Bilingual: Codable, Hashable, Sendable {
    public var en: String
    public var zh: String

    public init(en: String, zh: String) {
        self.en = en
        self.zh = zh
    }

    public var text: String { L(zh, en) }
}
