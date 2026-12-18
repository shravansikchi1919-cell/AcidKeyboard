import Foundation

/// Keyboard colour themes, matching the AcidKeyboard Mobile app.
/// The actual colours live in the keyboard extension (UIKit);
/// this enum is the shared, persisted choice.
enum KeyboardTheme: String, CaseIterable, Identifiable {
    case indigoPro = "Indigo Pro"
    case neonGaming = "Neon Gaming"
    case sunset = "Sunset"
    case monoMinimal = "Mono Minimal"

    var id: String { rawValue }

    /// The next theme, for cycling from the keyboard toolbar.
    var next: KeyboardTheme {
        let all = KeyboardTheme.allCases
        let index = all.firstIndex(of: self) ?? 0
        return all[(index + 1) % all.count]
    }
}
