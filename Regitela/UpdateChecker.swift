import Combine
import Foundation
import SwiftUI
import UIKit

/// Checks GitHub for a newer release and shows a small reminder.
/// Failure is silent (just a log line): the app keeps working offline.
final class UpdateChecker: ObservableObject {
    struct Release: Identifiable {
        let tag: String      // e.g. v1.5.1-build27
        let version: String  // e.g. 1.5.1
        let build: String    // e.g. 27
        let url: URL
        var id: String { tag }
    }

    static let shared = UpdateChecker()

    @Published var available: Release?

    /// Public releases Atom feed: not subject to the GitHub API rate limit
    /// (api.github.com returns 403 "rate limit exceeded" for many users/IPs,
    /// which silently broke the check before).
    private static let feedURL = URL(string: "https://github.com/TrollStoreX/Regitela-DelayOTA/releases.atom")!
    /// Where "Go to Download" sends the user.
    static let downloadPageURL = URL(string: "https://t.me/iOS_TrollStore/8697")!
    private static let skippedKey = "skippedUpdateTag"
    private var started = false

    private init() {}

    func checkIfNeeded() {
        if started { return }
        started = true
        dispatchCheck()
    }

    /// Also used by the manual refresh.
    func check(force: Bool = true) {
        dispatchCheck()
    }

    private func dispatchCheck() {
        var request = URLRequest(url: Self.feedURL)
        request.timeoutInterval = 12
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("DelayedOTA", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                print("update check failed: \(error.localizedDescription)")
                return
            }
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                print("update check: HTTP \(http.statusCode)")
                return
            }
            guard let data = data,
                  let feed = String(data: data, encoding: .utf8),
                  let tag = Self.latestTag(inFeed: feed) else {
                print("update check: cannot find a release in the feed")
                return
            }
            guard let remote = Self.parse(tag: tag) else {
                print("update check: cannot parse tag \(tag)")
                return
            }
            let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
            let currentBuild = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
            // Only the marketing version is compared: the "-buildNN" part of
            // the tag is the GitHub Actions run number, not CFBundleVersion,
            // so it can never be matched against the local build number.
            let versionCompare = DelayedOTAEntry.compareVersions(remote.version, currentVersion)
            let isNewer = versionCompare > 0
            print("update check: local \(currentVersion) (\(currentBuild)), remote \(remote.version) (tag \(tag)) -> \(isNewer ? "newer" : "up to date")")
            guard isNewer else { return }
            if UserDefaults.standard.string(forKey: Self.skippedKey) == tag {
                print("update check: \(tag) skipped by user")
                return
            }
            let release = Release(tag: tag, version: remote.version, build: remote.build, url: Self.downloadPageURL)
            DispatchQueue.main.async {
                self.available = release
            }
        }.resume()
    }

    /// First <entry> of the Atom feed is the latest release; the tag is in
    /// its link href: .../releases/tag/v1.5.0-build27
    private static func latestTag(inFeed xml: String) -> String? {
        guard let entryRange = xml.range(of: "<entry>") else { return nil }
        let entry = xml[entryRange.upperBound...]
        guard let linkRange = entry.range(of: "/releases/tag/") else { return nil }
        let rest = entry[linkRange.upperBound...]
        guard let end = rest.firstIndex(where: { $0 == "\"" || $0 == "<" }) else { return nil }
        let tag = String(rest[rest.startIndex..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
        return tag.isEmpty ? nil : tag
    }

    private static func parse(tag: String) -> (version: String, build: String)? {
        // tag_name format: v1.5.1-build27
        let trimmed = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard let range = trimmed.range(of: "-build") else { return nil }
        let version = String(trimmed[trimmed.startIndex..<range.lowerBound])
        let build = String(trimmed[range.upperBound...])
        guard !version.isEmpty, !build.isEmpty else { return nil }
        return (version, build)
    }

    /// "Later": don't remind again for this tag (a newer tag will remind).
    func snooze(_ release: Release) {
        UserDefaults.standard.set(release.tag, forKey: Self.skippedKey)
        available = nil
    }

    func openRelease(_ release: Release) {
        UIApplication.shared.open(release.url)
        available = nil
    }
}

struct UpdateNoticeView: View {
    let release: UpdateChecker.Release
    let onLater: () -> Void
    let onOpen: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                Text(L("New version available"))
                    .font(.headline)
                    .multilineTextAlignment(.center)
                Text(String(format: L("Version %@ is available. Tap Go to Download to get it."), release.version))
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: onOpen) {
                    Text(L("Go to Download"))
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.accentColor.opacity(0.16))
                        )
                }
                .buttonStyle(PlainButtonStyle())

                Button(action: onLater) {
                    Text(L("Don't Show Again"))
                        .font(.body)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(PlainButtonStyle())
            }
            .padding(20)
            .frame(maxWidth: 300)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(.secondarySystemBackground))
            )
            .shadow(color: Color.black.opacity(0.25), radius: 20, x: 0, y: 8)
        }
    }
}
