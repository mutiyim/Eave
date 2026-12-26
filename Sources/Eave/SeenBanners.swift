import Foundation

/// Decides which banners are new. A banner stays on screen for several polls and
/// must be reported once, but the same text sent again is a new notification.
struct SeenBanners {
    /// Banners macOS gave no id are told apart by their text alone, so the same
    /// text counts as the same banner for this long.
    static let textLifetime: TimeInterval = 10 * 60
    /// With an id a repeat is unmistakable, so it can be remembered much longer.
    static let idLifetime: TimeInterval = 24 * 60 * 60

    private struct Key: Hashable {
        let id: String?
        let content: String
    }

    private var lastSeen: [Key: Date] = [:]

    /// Records a banner and returns whether it is new.
    mutating func isNew(id: String?, content: String, at now: Date) -> Bool {
        // Only a UUID names one notification; any other identifier could be shared.
        let unique = id.flatMap { UUID(uuidString: $0) }?.uuidString
        // The text stays part of the key: an app can update a notification in place.
        let key = Key(id: unique, content: content)
        return lastSeen.updateValue(now, forKey: key) == nil
    }

    mutating func prune(at now: Date) {
        lastSeen = lastSeen.filter { key, date in
            now.timeIntervalSince(date) < (key.id == nil ? Self.textLifetime : Self.idLifetime)
        }
    }
}
