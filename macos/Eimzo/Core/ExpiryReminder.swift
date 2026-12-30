import Foundation
import UserNotifications

/// Tells the person a key is about to expire while there is still time to get a new one: once at
/// a month, once at a week, once on the last day.
@MainActor
enum ExpiryReminder {
    private static let sentKey = "expiryRemindersSent"
    nonisolated static let thresholds: [Int64] = [1, 7, 30]

    /// The reminder a key is due, if any: the tightest threshold its remaining days are within.
    nonisolated static func threshold(daysRemaining: Int64) -> Int64? {
        daysRemaining < 0 ? nil : thresholds.first { daysRemaining <= $0 }
    }

    static func remind(about cards: [KeyCardModel], locale: Locale) async {
        var sent = Set(UserDefaults.standard.stringArray(forKey: sentKey) ?? [])
        for card in cards {
            guard case let .expiringSoon(days) = card.presentation.validity,
                  let threshold = threshold(daysRemaining: days)
            else { continue }
            let id = "\(CardStyles.id(alias: card.key.alias))-\(threshold)"
            guard !sent.contains(id) else { continue }

            // Asked for here and not at launch: by now there is a reason to show for it.
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            let content = UNMutableNotificationContent()
            content.title = locale.localizedAppString("Your key expires soon")
            content.body = locale.localizedAppString("%@. Days left: %@", card.title, String(days))
            do {
                try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
                sent.insert(id)
                UserDefaults.standard.set(Array(sent), forKey: sentKey)
            } catch { continue }
        }
    }
}
