import CryptoKit
import Foundation
import Observation

/// How one key's card looks: its colour, and a name of the person's own choosing.
struct CardStyle: Codable, Equatable {
    var color: CardColor
    var title: String?
}

enum CardColor: String, Codable, CaseIterable, Identifiable {
    case blue, teal, purple, orange, pink, green, graphite, red

    var id: String { rawValue }
}

/// Remembers every card's look.
///
/// Cards are filed under a hash of the key's alias rather than its path: the alias belongs to the
/// certificate, so a key keeps its colour when its file moves, and a preferences file full of
/// names and identifiers is exactly what `SavedPasswordStore` already avoids for the same reason.
@MainActor
@Observable
final class CardStyles {
    private static let defaultsKey = "cardStyles"
    private var styles: [String: CardStyle]

    init() {
        let data = UserDefaults.standard.data(forKey: Self.defaultsKey) ?? Data()
        styles = (try? JSONDecoder().decode([String: CardStyle].self, from: data)) ?? [:]
    }

    nonisolated static func id(alias: String) -> String {
        SHA256.hash(data: Data(alias.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    subscript(alias: String) -> CardStyle {
        styles[Self.id(alias: alias)] ?? CardStyle(color: .blue)
    }

    func setColor(_ color: CardColor, alias: String) {
        var style = self[alias]
        style.color = color
        store(style, alias: alias)
    }

    func setTitle(_ title: String, alias: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var style = self[alias]
        style.title = trimmed.isEmpty ? nil : String(trimmed.prefix(40))
        store(style, alias: alias)
    }

    /// Gives each new key the colour fewest of the present ones have, so two cards look alike
    /// only once there are more keys than colours.
    func assignColors(to aliases: [String]) {
        var used = aliases.compactMap { styles[Self.id(alias: $0)]?.color }
        for alias in aliases where styles[Self.id(alias: alias)] == nil {
            let color = CardColor.allCases.min { first, second in
                used.filter { $0 == first }.count < used.filter { $0 == second }.count
            } ?? .blue
            used.append(color)
            store(CardStyle(color: color), alias: alias)
        }
    }

    private func store(_ style: CardStyle, alias: String) {
        styles[Self.id(alias: alias)] = style
        UserDefaults.standard.set(try? JSONEncoder().encode(styles), forKey: Self.defaultsKey)
    }
}
