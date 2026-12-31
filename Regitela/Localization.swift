import Foundation

/// iOS 14-compatible replacement for String(localized:).
/// Keys stay identical to Localizable.xcstrings.
func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

/// Localized medium date + short time, e.g. "Jan 24, 2027 at 8:00 AM".
/// Replaces Date.formatted(date: .abbreviated, time: .shortened).
func formatDateShortTime(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .short
    return formatter.string(from: date)
}

/// Localized medium date + medium time (with seconds).
/// Replaces Date.formatted(date: .abbreviated, time: .standard).
func formatDateStandardTime(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .medium
    return formatter.string(from: date)
}
