import Foundation

/// Every sentence of the window, in the language the person chose.
///
/// The sentences live in one file, `Resources/Localizable.xcstrings`. It is Apple's String
/// Catalog format, so Xcode and translation tools open it, but the app reads the file
/// itself: it does not depend on how the app was built. A sentence names what it needs
/// between braces, `{drive}` or `{n}`, so a translator can move the words around. A
/// sentence with a number has one form per plural category of its language, chosen by `n`.
final class L10n: ObservableObject, @unchecked Sendable {
    static let shared = L10n()

    struct Language: Identifiable, Equatable {
        let code: String
        let name: String        // written in the language itself
        let locale: String      // how numbers and dates are written
        var id: String { code }
    }

    static let languages = [
        Language(code: "en", name: "English", locale: "en_GB"),
        Language(code: "es", name: "Español", locale: "es_AR"),
    ]

    private enum Form {
        case plain(String)
        case plural([String: String])
    }

    @Published var language: String {
        didSet { if remember && chosen { UserDefaults.standard.set(language, forKey: "language") } }
    }

    /// Trials and still pictures change the language without it being kept for next time.
    var remember = true

    /// False while the app works out its language at start: only a person's choice is kept,
    /// so that an app nobody set a language in opens in Spanish.
    private var chosen = false

    private var table: [String: [String: Form]] = [:]       // key -> language -> sentence
    private(set) var keys: Set<String> = []

    private init() {
        language = "en"
        load()
        if let saved = UserDefaults.standard.string(forKey: "language"), isReady(saved) {
            language = saved
        } else {
            // Spanish until someone picks English, whatever the language of the Mac (decision 65).
            language = isReady("es") ? "es" : "en"
        }
        chosen = true
    }

    var locale: Locale {
        Locale(identifier: Self.languages.first { $0.code == language }?.locale ?? "en_GB")
    }

    /// A language can be chosen once nearly all of its sentences are written. Until then
    /// the picker shows it as coming, and the window stays in a language that is whole.
    func isReady(_ code: String) -> Bool {
        guard Self.languages.contains(where: { $0.code == code }) else { return false }
        if code == "en" { return true }
        let done = table.values.filter { $0[code] != nil }.count
        return !table.isEmpty && done * 10 >= table.count * 9
    }

    // ---- reading the catalog ---------------------------------------------------------

    private func load() {
        guard let url = Assets.url("Localizable.xcstrings"),
              let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let strings = root["strings"] as? [String: Any] else { return }
        for (key, value) in strings {
            guard let entry = value as? [String: Any],
                  let localizations = entry["localizations"] as? [String: Any] else { continue }
            var forms: [String: Form] = [:]
            for (lang, raw) in localizations {
                guard let loc = raw as? [String: Any] else { continue }
                if let unit = loc["stringUnit"] as? [String: Any], let text = unit["value"] as? String {
                    forms[lang] = .plain(text)
                } else if let variations = loc["variations"] as? [String: Any],
                          let plural = variations["plural"] as? [String: Any] {
                    var byCategory: [String: String] = [:]
                    for (category, item) in plural {
                        if let unit = (item as? [String: Any])?["stringUnit"] as? [String: Any],
                           let text = unit["value"] as? String {
                            byCategory[category] = text
                        }
                    }
                    if !byCategory.isEmpty { forms[lang] = .plural(byCategory) }
                }
            }
            table[key] = forms
        }
        keys = Set(table.keys)
    }

    // ---- saying a sentence -------------------------------------------------------------

    func text(_ key: String, _ args: [String: Any] = [:]) -> String {
        guard let forms = table[key] else { return key }
        let lang = forms[language] != nil ? language : "en"
        guard let form = forms[lang] else { return key }
        let template: String
        switch form {
        case .plain(let text): template = text
        case .plural(let byCategory):
            let n = (args["n"] as? Int) ?? Int((args["n"] as? Double) ?? 0)
            template = byCategory[Self.category(n, lang)] ?? byCategory["other"] ?? key
        }
        return fill(template, args)
    }

    /// Which plural form a number takes. Japanese and Chinese have one form. French and
    /// Brazilian Portuguese say zero like one. The others say only one like one.
    static func category(_ n: Int, _ lang: String) -> String {
        switch lang {
        case "ja", "zh-Hans": return "other"
        case "fr", "pt-BR": return n == 0 || n == 1 ? "one" : "other"
        default: return n == 1 ? "one" : "other"
        }
    }

    /// Put each value where the sentence names it. Braces around a word that is not one
    /// of the values stay as they are: some sentences show a pattern such as {yyyy}.
    private func fill(_ template: String, _ args: [String: Any]) -> String {
        guard !args.isEmpty, template.contains("{") else { return template }
        var out = ""
        var rest = Substring(template)
        while let open = rest.firstIndex(of: "{") {
            out += rest[..<open]
            guard let close = rest[open...].firstIndex(of: "}") else { break }
            let name = String(rest[rest.index(after: open)..<close])
            if let value = args[name] {
                out += show(value)
            } else {
                out += rest[open...close]
            }
            rest = rest[rest.index(after: close)...]
        }
        return out + rest
    }

    private func show(_ value: Any) -> String {
        switch value {
        case let n as Int: return n.formatted(.number.locale(locale))
        case let s as String: return s
        default: return "\(value)"
        }
    }
}

/// The sentence called `key`, in the chosen language.
func t(_ key: String, _ args: [String: Any] = [:]) -> String {
    L10n.shared.text(key, args)
}
