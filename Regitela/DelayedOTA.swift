import Foundation
import Combine
import UIKit

struct DelayedOTAEntry: Identifiable, Hashable {
    let categoryTitle: String
    let platform: String
    let version: String
    let build: String?
    let expiry: Date?
    let isLatest: Bool
    let alternate: Bool
    let mdmUnavailable: Bool
    let delayDays: Int?

    var id: String { "\(categoryTitle)|\(platform)|\(version)|\(build ?? "")|\(alternate)" }

    var title: String {
        if let build = build, !build.isEmpty {
            return "\(platform) \(version) (\(build))"
        }
        return "\(platform) \(version)"
    }

    var canDownload: Bool { downloadUnavailableReason == nil && expiry != nil }

    /// Reason text shown under the row. The "not higher than current version"
    /// notice is not shown (the row just gets the disabled icon).
    var visibleDownloadUnavailableReason: String? {
        guard let reason = downloadUnavailableReason else { return nil }
        if reason == L("Not higher than current version") { return nil }
        return reason
    }

    /// Why this row must not be downloaded on this device, if any.
    /// The other platform's rows stay visible but are not downloadable.
    var downloadUnavailableReason: String? {
        if isLatest { return nil }
        let devicePlatform = UIDevice.current.userInterfaceIdiom == .pad ? "iPadOS" : "iOS"
        if platform != devicePlatform {
            return String(format: L("Download on %@"), platform == "iPadOS" ? "iPad" : "iPhone")
        }
        let system = ProcessInfo.processInfo.operatingSystemVersion
        if alternate && (system.majorVersion < 14 || (system.majorVersion == 14 && system.minorVersion < 5)) {
            return platform == "iPadOS" ? L("Minimum requirement iPadOS 14.5") : L("Minimum requirement iOS 14.5")
        }
        let current = "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"
        if Self.compareVersions(version, current) <= 0 {
            return L("Not higher than current version")
        }
        guard let delayDays = delayDays, delayDays >= 1 else {
            return L("No delay data (offline snapshot)")
        }
        return nil
    }

    static func compareVersions(_ a: String, _ b: String) -> Int {
        let av = a.split(separator: ".").map { Int($0) ?? 0 }
        let bv = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<Swift.max(av.count, bv.count) {
            let x = i < av.count ? av[i] : 0
            let y = i < bv.count ? bv[i] : 0
            if x != y { return x < y ? -1 : 1 }
        }
        return 0
    }
}

struct DelayedOTACategory: Identifiable, Hashable {
    let title: String
    var entries: [DelayedOTAEntry]

    var id: String { title }

    var localizedTitle: String {
        // Category titles come from the data source; translations for
        // the known titles live in Localizable.xcstrings.
        L(title)
    }
}

enum DelayedOTAError: LocalizedError {
    case badResponse(Int)
    case parseFailed
    case expired
    case noExpiry
    case invalidDelay
    case blocked(String)

    var errorDescription: String? {
        switch self {
        case .badResponse(let code):
            return "Delayed OTA source returned HTTP \(code)."
        case .parseFailed:
            return "Couldn't parse delayed OTA resources. Pull to refresh."
        case .expired:
            return "This delayed OTA window has expired."
        case .noExpiry:
            return "No expiration date is available for this version."
        case .invalidDelay:
            return L("No valid delay for this version. Refresh and try again.")
        case .blocked(let reason):
            return reason
        }
    }
}

final class DelayedOTAStore: ObservableObject {
    @Published private(set) var categories: [DelayedOTACategory] = []
    @Published private(set) var lastUpdatedText: String?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var isUsingSnapshot = false

    private var hasLoaded = false
    private static let sourceURL = URL(string: "https://dhinakg.github.io/check-pallas/minified-v3.json")!
    private static let templateURL = URL(string: "https://dhinakg.github.io/check-pallas/template.mobileconfig")!

    private static let homeTitles = [
        "iOS (devices supporting iOS 27)",
        "iPadOS (devices supporting iPadOS 27)",
    ]

    var homeCategories: [DelayedOTACategory] {
        // This device's platform first; the other stays visible below.
        let titles = UIDevice.current.userInterfaceIdiom == .pad
            ? Array(Self.homeTitles.reversed()) : Self.homeTitles
        return titles.compactMap { title in
            categories.first { $0.title == title }
        }
    }

    var oldCategories: [DelayedOTACategory] {
        categories.filter {
            !Self.homeTitles.contains($0.title)
                && !$0.title.hasPrefix("tvOS")
                && !$0.title.hasPrefix("macOS")
        }
    }

    /// iOS 27.0.1 first, then the iOS 26.7.1 alternate, from the iOS
    /// table. Expired entries disappear instead of counting down.
    var countdownEntries: [DelayedOTAEntry] {
        let source = categories.first { $0.title == Self.homeTitles[0] }?.entries ?? []
        return ["27.0.1", "26.7.1"].compactMap { version in
            source.first { $0.platform == "iOS" && $0.version == version }
        }.filter { ($0.expiry?.timeIntervalSinceNow ?? 0) > 0 }
    }

    /// Loads resources; completion is called on the main queue.
    func load(force: Bool = false, completion: (() -> Void)? = nil) {
        if isLoading { completion?(); return }
        if hasLoaded && !force { completion?(); return }
        isLoading = true

        var request = URLRequest(url: Self.sourceURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        request.setValue("DelayedOTA/1.3.0", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self = self else { completion?(); return }
                defer {
                    self.isLoading = false
                    completion?()
                }
                do {
                    if let error = error { throw error }
                    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                        throw DelayedOTAError.badResponse(http.statusCode)
                    }
                    guard let data = data else { throw DelayedOTAError.parseFailed }
                    let parsed = try DelayedOTAParser.parse(data)
                    self.categories = parsed.categories
                    self.lastUpdatedText = parsed.lastUpdated
                    self.errorMessage = nil
                    self.isUsingSnapshot = false
                    self.hasLoaded = true
                    print("delayed OTA: loaded \(self.categories.count) categories, \(self.categories.reduce(0) { $0 + $1.entries.count }) entries")
                    if let lastUpdatedText = self.lastUpdatedText {
                        print("delayed OTA: last updated \(lastUpdatedText)")
                    }
                } catch {
                    print("delayed OTA load failed: \(describeError(error))")
                    if self.categories.isEmpty {
                        // Bundled snapshot so the countdown still works offline.
                        self.categories = DelayedOTASnapshot.categories
                        self.lastUpdatedText = DelayedOTASnapshot.lastUpdated
                        self.isUsingSnapshot = true
                    }
                    self.errorMessage = describeError(error)
                    self.hasLoaded = true
                }
            }
        }.resume()
    }

    /// Builds the .mobileconfig for an entry and returns a shareable file URL.
    /// Same as the website: fetch its template and replace {DELAYPERIOD}
    /// with the row's delay in days. Falls back to a local template with the
    /// same restrictions payload if the template can't be fetched.
    func makeProfile(for entry: DelayedOTAEntry,
                     completion: @escaping (Result<URL, Error>) -> Void) {
        guard let expiry = entry.expiry else {
            completion(.failure(DelayedOTAError.noExpiry)); return
        }
        guard expiry.timeIntervalSinceNow > 0 else {
            completion(.failure(DelayedOTAError.expired)); return
        }
        if let reason = entry.downloadUnavailableReason {
            completion(.failure(DelayedOTAError.blocked(reason))); return
        }
        guard let delay = entry.delayDays, delay >= 1 else {
            completion(.failure(DelayedOTAError.invalidDelay)); return
        }
        print("delayed OTA profile: \(entry.title), delay \(delay) days, expires \(expiry)")

        var request = URLRequest(url: Self.templateURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        URLSession.shared.dataTask(with: request) { data, response, error in
            let text: String
            do {
                if let error = error { throw error }
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    throw DelayedOTAError.badResponse(http.statusCode)
                }
                guard let data = data,
                      let template = String(data: data, encoding: .utf8),
                      template.contains("{DELAYPERIOD}") else {
                    throw DelayedOTAError.parseFailed
                }
                text = template.replacingOccurrences(of: "{DELAYPERIOD}", with: String(delay))
                print("delayed OTA profile: used upstream template")
            } catch {
                print("delayed OTA template fetch failed, using local template: \(describeError(error))")
                text = Self.localTemplate(delay: delay, entry: entry, expiry: expiry)
            }

            DispatchQueue.main.async {
                do {
                    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    let name = "DelayedOTA-\(entry.platform)-\(entry.version)-\(delay)days.mobileconfig"
                    let url = documents.appendingPathComponent(name)
                    try text.write(to: url, atomically: true, encoding: .utf8)
                    completion(.success(url))
                } catch {
                    completion(.failure(error))
                }
            }
        }.resume()
    }

    private static func localTemplate(delay: Int, entry: DelayedOTAEntry, expiry: Date) -> String {
        let payloadUUID = UUID().uuidString
        let profileUUID = UUID().uuidString
        let profile: [String: Any] = [
            "PayloadContent": [[
                "PayloadType": "com.apple.applicationaccess",
                "PayloadIdentifier": "com.apple.applicationaccess.\(payloadUUID)",
                "PayloadUUID": payloadUUID,
                "PayloadVersion": 1,
                "PayloadDisplayName": "Restrictions",
                "PayloadDescription": "Configures restrictions",
                "enforcedSoftwareUpdateDelay": delay,
                "forceDelayedSoftwareUpdates": true,
            ]],
            "PayloadType": "Configuration",
            "PayloadIdentifier": "com.trollstorex.regitela.delayedota.\(entry.version).\(delay)",
            "PayloadUUID": profileUUID,
            "PayloadVersion": 1,
            "PayloadDisplayName": "OTA Delay - \(delay) Days",
            "PayloadDescription": "Delay updates for \(delay) days",
            "PayloadOrganization": "Delayed OTA",
            "PayloadRemovalDisallowed": false,
        ]
        let data = (try? PropertyListSerialization.data(
            fromPropertyList: profile, format: .xml, options: 0)) ?? Data()
        return String(data: data, encoding: .utf8) ?? ""
    }
}

// MARK: - Parser

/// Parses https://dhinakg.github.io/check-pallas/minified-v3.json
/// Top level: category title -> row array, plus a "_date" stamp.
/// Row: name, alternate, date (ISO 8601 UTC or null), delay, latest,
/// imminent, mdm_available, mdm_only.
private enum DelayedOTAParser {
    struct Result {
        let categories: [DelayedOTACategory]
        let lastUpdated: String?
    }

    // Page order; unknown categories keep their relative order after these.
    private static let knownOrder = [
        "iOS (devices supporting iOS 27)",
        "iOS Legacy v4 (devices supporting up to iOS 18)",
        "iOS Legacy v3 (devices supporting up to iOS 16)",
        "iOS Legacy v2 (device supporting up to iOS 15)",
        "iOS Legacy (device supporting up to iOS 12)",
        "iPadOS (devices supporting iPadOS 27)",
        "iPadOS Legacy v6 (devices supporting up to iPadOS 26)",
        "iPadOS Legacy v5 (devices supporting up to iPadOS 18)",
        "iPadOS Legacy v4 (devices supporting up to iPadOS 17)",
        "iPadOS Legacy v3 (devices supporting up to iPadOS 16)",
        "iPadOS Legacy v2 (devices supporting up to iPadOS 15)",
        "iPadOS Legacy (devices supporting up to iOS 12)",
        "tvOS (devices supporting tvOS 27)",
        "tvOS Legacy (devices supporting up to tvOS 26)",
        "macOS",
    ]

    static func parse(_ data: Data) throws -> Result {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any] else {
            throw DelayedOTAError.parseFailed
        }

        var lastUpdated: String?
        if let stamp = root["_date"] as? String {
            lastUpdated = stamp
        } else if let stamp = root["_date"] as? NSNumber {
            let seconds = stamp.doubleValue > 10_000_000_000
                ? stamp.doubleValue / 1000 : stamp.doubleValue
            lastUpdated = formatDateStandardTime(Date(timeIntervalSince1970: seconds))
        }

        let titles = root.keys
            .filter { $0 != "_date" }
            .sorted { a, b in
                let ia = knownOrder.firstIndex(of: a) ?? Int.max
                let ib = knownOrder.firstIndex(of: b) ?? Int.max
                return ia == ib ? a < b : ia < ib
            }

        var categories: [DelayedOTACategory] = []
        for title in titles {
            guard let rows = root[title] as? [[String: Any]] else { continue }
            let entries = rows.compactMap { row -> DelayedOTAEntry? in
                guard let name = row["name"] as? String else { return nil }
                let parsed = parseName(name)
                let isLatest = (row["latest"] as? Bool) ?? false
                let expiry = isLatest ? nil : parseDate(row["date"])
                return DelayedOTAEntry(
                    categoryTitle: title,
                    platform: parsed.platform,
                    version: parsed.version,
                    build: parsed.build,
                    expiry: expiry,
                    isLatest: isLatest,
                    alternate: (row["alternate"] as? Bool) ?? false,
                    mdmUnavailable: !((row["mdm_available"] as? Bool) ?? true),
                    delayDays: (row["delay"] as? NSNumber)?.intValue
                )
            }
            if !entries.isEmpty {
                categories.append(DelayedOTACategory(title: title, entries: entries.sortedByVersionAscending))
            }
        }

        let homeFound = DelayedOTAStore.homeTitlesForParser.allSatisfy { title in
            categories.contains { $0.title == title }
        }
        guard homeFound else { throw DelayedOTAError.parseFailed }
        return Result(categories: categories, lastUpdated: lastUpdated)
    }

    private static func parseName(_ name: String)
        -> (platform: String, version: String, build: String?) {
        // "iOS 27.0.1 (24A446)"; macOS rows may carry a marketing name.
        let pattern = #"^(iOS|iPadOS|tvOS|macOS)\s+([0-9]+(?:\.[0-9]+)*)\s*(?:\(([^)]+)\))?"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(
               in: name, range: NSRange(name.startIndex..., in: name)) {
            func group(_ index: Int) -> String? {
                guard index < match.numberOfRanges,
                      let range = Range(match.range(at: index), in: name)
                else { return nil }
                let value = String(name[range])
                return value.isEmpty ? nil : value
            }
            if let platform = group(1), let version = group(2) {
                return (platform, version, group(3))
            }
        }
        let parts = name.split(separator: " ", maxSplits: 1).map(String.init)
        return (parts.first ?? name, parts.count > 1 ? parts[1] : "", nil)
    }

    private static func parseDate(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text)
    }
}

extension DelayedOTAStore {
    fileprivate static var homeTitlesForParser: [String] { homeTitles }
}

// MARK: - Offline snapshot (captured 2026-12-31, Asia/Shanghai)

private enum DelayedOTASnapshot {
    static let lastUpdated = "2026/12/31 00:31:19 (bundled snapshot)"

    private static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        // Page showed 08:00 Asia/Shanghai, which is 00:00 UTC.
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.timeZone = TimeZone(secondsFromGMT: 0)
        return Calendar(identifier: .gregorian).date(from: components) ?? .distantPast
    }

    private static func entries(platform: String, category: String) -> [DelayedOTAEntry] {
        [
            ("27.3.1", "24C101", nil, false, false, nil),
            ("27.3", "24C69", date(2027, 3, 21), false, false, nil),
            ("27.2.1", "24B156", date(2027, 3, 14), false, false, nil),
            ("26.7.3", "23H131", date(2027, 3, 14), true, true, nil),
            ("27.2", "24B119", date(2027, 2, 7), false, false, nil),
            ("26.7.2", "23H128", date(2027, 2, 7), true, true, nil),
            ("27.0.1", "24A446", date(2027, 1, 24), false, false, 90),
            ("26.7.1", "23H30", date(2027, 1, 24), true, true, 90),
        ].map { version, build, expiry, alternate, mdm, delay in
            DelayedOTAEntry(
                categoryTitle: category,
                platform: platform,
                version: version,
                build: build,
                expiry: expiry,
                isLatest: expiry == nil,
                alternate: alternate,
                mdmUnavailable: mdm,
                delayDays: delay
            )
        }.sortedByVersionAscending
    }

    static var categories: [DelayedOTACategory] {
        [
            DelayedOTACategory(
                title: "iOS (devices supporting iOS 27)",
                entries: entries(platform: "iOS", category: "iOS (devices supporting iOS 27)")),
            DelayedOTACategory(
                title: "iPadOS (devices supporting iPadOS 27)",
                entries: entries(platform: "iPadOS", category: "iPadOS (devices supporting iPadOS 27)")),
        ]
    }
}


extension Array where Element == DelayedOTAEntry {
    /// Smallest version first, e.g. 26.7.1 above 27.0.1.
    var sortedByVersionAscending: [DelayedOTAEntry] {
        sorted { a, b in
            let av = a.version.split(separator: ".").map { Int($0) ?? 0 }
            let bv = b.version.split(separator: ".").map { Int($0) ?? 0 }
            for i in 0..<Swift.max(av.count, bv.count) {
                let x = i < av.count ? av[i] : 0
                let y = i < bv.count ? bv[i] : 0
                if x != y { return x < y }
            }
            if a.alternate != b.alternate { return !a.alternate }
            return (a.build ?? "") < (b.build ?? "")
        }
    }
}
