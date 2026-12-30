import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var console = Console()
    @StateObject private var store = DelayedOTAStore()

    var body: some View {
        TabView {
            NavigationStack {
                HomeView(console: console, store: store)
            }
            .tabItem { Label("Home", systemImage: "house") }

            NavigationStack {
                OldVersionsView(store: store)
            }
            .tabItem { Label("Old Versions", systemImage: "clock.arrow.circlepath") }

            NavigationStack {
                AboutView()
            }
            .tabItem { Label("About", systemImage: "info.circle") }
        }
        .onAppear { console.start() }
        .task { await store.load() }
    }
}

// MARK: - Home

private struct HomeView: View {
    @ObservedObject var console: Console
    @ObservedObject var store: DelayedOTAStore

    @State private var exportedLog: ShareItem?
    @State private var exportError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                CountdownCard(store: store)

                SupervisedCard()

                Label {
                    Text("Delayed OTA profiles are not supported on iOS 27 and above. If you are on iOS 27 or above, you will not be able to use these.")
                        .font(.footnote)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard(cornerRadius: 18)

                if store.isLoading && store.categories.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading delayed OTA resources…")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else if let error = store.errorMessage, store.categories.isEmpty {
                    VStack(spacing: 10) {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                        Button("Retry") {
                            Task { await store.load(force: true) }
                        }
                        .glassButtonStyle()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(16)
                    .glassCard(cornerRadius: 18)
                } else {
                    ForEach(store.homeCategories) { category in
                        DelayedOTACategorySection(category: category, store: store)
                    }
                }

                sourceFooter
            }
            .padding(16)
        }
        .background { GlassBackdrop() }
        .navigationTitle("Delayed OTA")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    exportLog()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .glassButtonStyle()
                .accessibilityLabel("Export Log")
            }
        }
        .sheet(item: $exportedLog) { item in
            ShareSheet(items: [item.url])
        }
        .alert("Export Log", isPresented: Binding(
            get: { exportError != nil },
            set: { if !$0 { exportError = nil } }
        )) {
            Button("OK", role: .cancel) { exportError = nil }
        } message: {
            Text(exportError ?? "")
        }
        .refreshable { await store.load(force: true) }
    }

    private var sourceFooter: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let updated = store.lastUpdatedText {
                Text("Last updated: \(updated)")
            }
            Text("Source: dhinakg.github.io/delayed-otas.html")
            Text("Apple may pull a version at any time. Expiration dates are estimates.")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func exportLog() {
        do {
            exportedLog = ShareItem(url: try console.exportFile())
        } catch {
            exportError = describeError(error)
            print("log export failed: \(describeError(error))")
        }
    }
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - Countdown

private struct CountdownCard: View {
    @ObservedObject var store: DelayedOTAStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Delayed OTA Deadline", systemImage: "timer")
                .font(.headline)

            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(spacing: 12) {
                    ForEach(store.countdownEntries) { entry in
                        countdownRow(entry, now: context.date)
                    }
                    if store.countdownEntries.isEmpty {
                        Text(store.isLoading ? LocalizedStringKey("Loading…") : LocalizedStringKey("No deadline data yet. Pull to refresh."))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    @ViewBuilder
    private func countdownRow(_ entry: DelayedOTAEntry, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(remainingText(until: entry.expiry, now: now))
                    .font(.title3.weight(.bold).monospacedDigit())
                    .foregroundStyle(remainingColor(until: entry.expiry, now: now))
            }
            if let expiry = entry.expiry {
                Text("Expires \(expiry.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func remainingText(until expiry: Date?, now: Date) -> String {
        guard let expiry else { return "—" }
        let seconds = Int(expiry.timeIntervalSince(now))
        if seconds <= 0 { return String(localized: "Expired") }
        let days = seconds / 86400
        let hours = (seconds % 86400) / 3600
        let minutes = (seconds % 3600) / 60
        let secs = seconds % 60
        if days > 0 {
            return String(format: "%d%@ %02d:%02d:%02d", days, String(localized: "d"), hours, minutes, secs)
        }
        return String(format: "%02d:%02d:%02d", hours, minutes, secs)
    }

    private func remainingColor(until expiry: Date?, now: Date) -> Color {
        guard let expiry else { return .secondary }
        let seconds = expiry.timeIntervalSince(now)
        if seconds <= 0 { return .red }
        if seconds < 7 * 86400 { return .orange }
        return .primary
    }
}

// MARK: - Delayed OTA lists

struct DelayedOTACategorySection: View {
    let category: DelayedOTACategory
    @ObservedObject var store: DelayedOTAStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(category.localizedTitle)
                .font(.headline)

            VStack(spacing: 0) {
                ForEach(Array(category.entries.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 { Divider() }
                    DelayedOTAEntryRow(entry: entry, store: store)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }
}

private struct DelayedOTAEntryRow: View {
    let entry: DelayedOTAEntry
    @ObservedObject var store: DelayedOTAStore

    @State private var profileURL: ShareItem?
    @State private var profileError: String?
    @State private var busy = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title)
                    .font(.subheadline.weight(.medium))
                if entry.isLatest {
                    Text("Latest available")
                        .font(.caption)
                        .foregroundStyle(.green)
                } else if let expiry = entry.expiry {
                    Text("Expires \(expiry.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if entry.alternate {
                    Text("Alternate · iOS/iPadOS 14.5+ required")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                if entry.mdmUnavailable {
                    Text("Not available with MDM")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if entry.canDownload {
                Button {
                    download()
                } label: {
                    if busy {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.down.circle")
                            .font(.title3)
                    }
                }
                .glassButtonStyle()
                .disabled(busy)
                .accessibilityLabel("Install Profile")
                .contextMenu {
                    Button {
                        share()
                    } label: {
                        Label("Share Profile", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        .padding(.vertical, 8)
        .sheet(item: $profileURL) { item in
            ShareSheet(items: [item.url])
        }
        .alert("Download Profile", isPresented: Binding(
            get: { profileError != nil },
            set: { if !$0 { profileError = nil } }
        )) {
            Button("OK", role: .cancel) { profileError = nil }
        } message: {
            Text(profileError ?? "")
        }
    }

    private func download() {
        busy = true
        Task {
            do {
                let url = try await store.makeProfile(for: entry)
                try ProfileInstaller.shared.install(profileAt: url)
            } catch {
                profileError = describeError(error)
                print("profile failed for \(entry.title): \(describeError(error))")
            }
            busy = false
        }
    }

    private func share() {
        busy = true
        Task {
            do {
                profileURL = ShareItem(url: try await store.makeProfile(for: entry))
            } catch {
                profileError = describeError(error)
                print("profile failed for \(entry.title): \(describeError(error))")
            }
            busy = false
        }
    }
}

// MARK: - Old versions

private struct OldVersionsView: View {
    @ObservedObject var store: DelayedOTAStore
    @State private var expanded: Set<String> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if store.isLoading && store.categories.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading delayed OTA resources…")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else if store.oldCategories.isEmpty {
                    Text(store.errorMessage ?? String(localized: "No old version resources yet. Pull to refresh."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .glassCard(cornerRadius: 18)
                } else {
                    ForEach(store.oldCategories) { category in
                        DisclosureGroup(isExpanded: Binding(
                            get: { expanded.contains(category.id) },
                            set: { isOn in
                                if isOn { expanded.insert(category.id) }
                                else { expanded.remove(category.id) }
                            }
                        )) {
                            VStack(spacing: 0) {
                                ForEach(Array(category.entries.enumerated()), id: \.element.id) { index, entry in
                                    if index > 0 { Divider() }
                                    DelayedOTAEntryRow(entry: entry, store: store)
                                }
                            }
                            .padding(.top, 6)
                        } label: {
                            HStack {
                                Text(category.localizedTitle)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text("\(category.entries.count)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(14)
                        .glassCard(cornerRadius: 18)
                    }
                }
            }
            .padding(16)
        }
        .background { GlassBackdrop() }
        .navigationTitle("Old Versions")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.load(force: true) }
    }
}

// MARK: - About

private struct AboutView: View {
    private var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return build.isEmpty ? short : "\(short) (\(build))"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(spacing: 10) {
                    Image("Logo")
                        .resizable()
                        .frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    Text("Delayed OTA")
                        .font(.title2.weight(.semibold))
                    Text(version)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Supervised Mode switch and delayed OTA resources. All other upstream features were removed in this build.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(18)
                .glassCard()

                Link(destination: URL(string: "https://t.me/iOS_TrollStore")!) {
                    HStack(spacing: 12) {
                        Image("TelegramIcon")
                            .resizable()
                            .frame(width: 42, height: 42)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Telegram TrollStore Channel")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("t.me/iOS_TrollStore")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right.square")
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .glassCard(cornerRadius: 18)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("How to Use")
                        .font(.headline)
                    Text("Turn on Supervised Mode on the Home tab, quit the Settings app to apply, then download a delayed OTA profile for your target version and install it from Settings. Delayed OTA profiles do not work on iOS 27 and above.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("Don't enable Supervised Mode on a device that is already managed by MDM. Back up your device first.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard()

                VStack(alignment: .leading, spacing: 12) {
                    Text("Credits")
                        .font(.headline)
                    creditRow("Regitela", "ichitaso", url: "https://github.com/ichitaso/Regitela")
                    creditRow("Delayed OTAs", "dhinakg", url: "https://dhinakg.github.io/delayed-otas.html")
                    creditRow("worse_query", "forcequit (Taj C)", url: nil)
                    creditRow("hotd0g", "Simon Münch (lostfnm)", url: "https://github.com/lostfnm/hotd0g")
                    creditRow("AirBeep shim", "LinkPass888", url: nil)
                    Divider()
                    Text("Licensed under GPL-3.0, the same license as upstream Regitela.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard()
            }
            .padding(16)
        }
        .background { GlassBackdrop() }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func creditRow(_ name: String, _ author: String, url: String?) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.subheadline.weight(.medium))
                Text(author)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let url, let link = URL(string: url) {
                Link(destination: link) {
                    Image(systemName: "arrow.up.right.square")
                }
                .accessibilityLabel(name)
            }
        }
    }
}
