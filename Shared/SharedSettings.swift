import Foundation

/// Settings shared between the host app and the keyboard extension
/// through an App Group.
///
/// NOTE (security): the API key is stored in the App Group's
/// UserDefaults for simplicity in this personal-use project. That is
/// acceptable for a keyboard only you install on your own phone, but
/// do NOT ship this to the App Store as-is. For a public release,
/// point `endpoint` at your own backend proxy that holds the key
/// server-side, and leave the key field empty in the app.
enum SharedSettings {
    static let appGroupID = "group.com.shravan.acidkeyboard"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    private enum Key {
        static let endpoint = "ai.endpoint"
        static let model = "ai.model"
        static let apiKey = "ai.apiKey"
        static let tone = "ai.tone"
        static let theme = "keyboard.theme"
    }

    /// Any OpenAI-compatible chat-completions endpoint works
    /// (OpenAI, Azure OpenAI via a proxy, a local proxy, etc.).
    static var endpoint: String {
        get { defaults.string(forKey: Key.endpoint) ?? "https://api.openai.com/v1/chat/completions" }
        set { defaults.set(newValue, forKey: Key.endpoint) }
    }

    static var model: String {
        get { defaults.string(forKey: Key.model) ?? "gpt-4o-mini" }
        set { defaults.set(newValue, forKey: Key.model) }
    }

    static var apiKey: String {
        get { defaults.string(forKey: Key.apiKey) ?? "" }
        set { defaults.set(newValue, forKey: Key.apiKey) }
    }

    static var tone: Tone {
        get { Tone(rawValue: defaults.string(forKey: Key.tone) ?? "") ?? .professional }
        set { defaults.set(newValue.rawValue, forKey: Key.tone) }
    }

    static var theme: KeyboardTheme {
        get { KeyboardTheme(rawValue: defaults.string(forKey: Key.theme) ?? "") ?? .indigoPro }
        set { defaults.set(newValue.rawValue, forKey: Key.theme) }
    }
}
