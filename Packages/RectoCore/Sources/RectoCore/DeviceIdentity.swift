import Foundation

/// Stable per-install identifier written onto every mutable record so future
/// BYOS sync (iCloud Drive / WebDAV / kosync) can attribute changes.
public enum DeviceIdentity {
    public static let storageKey = "recto.deviceId"

    public static func current(defaults: UserDefaults = .standard) -> String {
        if let existing = defaults.string(forKey: storageKey), !existing.isEmpty {
            return existing
        }
        let identifier = UUID().uuidString
        defaults.set(identifier, forKey: storageKey)
        return identifier
    }
}
