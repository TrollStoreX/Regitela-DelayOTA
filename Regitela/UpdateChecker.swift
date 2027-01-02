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

    private static let latestURL = URL(string: "https://api.github.com/repos/TrollStoreX/Regitela-DelayOTA/releases/latest")!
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
        var request = URLRequest(url: Self.latestURL)
        request.timeoutInterval = 12
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("DelayedOTA", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                print("update check failed: \(error.localizedDescription)")
                return
            }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = json["tag_name"] as? String else {
                print("update check: unexpected response")
                return
            }
            guard let remote = Self.parse(tag: tag) else {
                print("update check: cannot parse tag \(tag)")
                return
            }
            let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
            let currentBuild = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
            let versionCompare = DelayedOTAEntry.compareVersions(remote.version, currentVersion)
            let remoteBuild = Int(remote.build) ?? 0
            let localBuild = Int(currentBuild) ?? 0
            let isNewer = versionCompare > 0 || (versionCompare == 0 && remoteBuild > localBuild)
            print("update check: local \(currentVersion) (\(currentBuild)), remote \(remote.version) (\(remote.build)) -> \(isNewer ? "newer" : "up to date")")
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
                Text(String(format: L("Version %@ (%@) is available. Open the release page to update."), release.version, release.build))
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
