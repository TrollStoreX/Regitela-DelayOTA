import Combine
import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var console = Console()
    @StateObject private var store = DelayedOTAStore()
    @ObservedObject private var supervisionDialog = SupervisionDialog.shared
    @ObservedObject private var updateChecker = UpdateChecker.shared
    @ObservedObject private var appNotice = AppNotice.shared

    var body: some View {
        ZStack {
        TabView {
            NavigationView {
                HomeView(console: console, store: store)
            }
            .navigationViewStyle(StackNavigationViewStyle())
            .tabItem { Label("Home", systemImage: "house") }

            NavigationView {
                OldVersionsView(store: store)
            }
            .navigationViewStyle(StackNavigationViewStyle())
            .tabItem { Label("Old Versions", systemImage: "clock.arrow.circlepath") }

            NavigationView {
                AboutView()
            }
            .navigationViewStyle(StackNavigationViewStyle())
            .tabItem { Label("About", systemImage: "info.circle") }
        }
        .onAppear {
            console.start()
            store.load()
            updateChecker.checkIfNeeded()
        }

        if let kind = supervisionDialog.kind {
            SupervisionDialogView(kind: kind) {
                supervisionDialog.dismiss()
            }
            .transition(.opacity)
            .zIndex(10)
        }

        if let release = updateChecker.available {
            UpdateNoticeView(release: release,
                             onLater: { updateChecker.snooze(release) },
                             onOpen: { updateChecker.openRelease(release) })
                .transition(.opacity)
                .zIndex(11)
        }

        if let kind = appNotice.kind {
            AppNoticeView(kind: kind,
                          onOpen: { AppNotice.shared.openGuide() },
                          onCancel: { AppNotice.shared.dismiss() })
                .transition(.opacity)
                .zIndex(12)
        }
        }
    }
}

// MARK: - Home

private struct HomeView: View {
    @ObservedObject var console: Console
    @ObservedObject var store: DelayedOTAStore

    @State private var exportedLog: ShareItem?
    @State private var exportError: String?
    @State private var showGuide = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(L("Make TrollStore Great Again!"))
                    .font(.system(size: 30, weight: .heavy))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)

                CountdownCard(store: store)

                DeviceInfoCard()

                OTAGuideCard()

                SupervisedCard()

                if isUnsandboxed {
                    UpdateBlockCard()
                }

                VStack(alignment: .leading, spacing: 8) {
                    Label {
                        Text(L("If you are already on iOS 27, this delayed update method is no longer supported. Use the MDM delay update method instead."))
                            .font(.footnote)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                    }
                    if let guide = URL(string: "https://t.me/TrollStorePro/5851894") {
                        Link(destination: guide) {
                            Label(L("MDM Delay Update Guide"), systemImage: "arrow.up.right.square")
                                .font(.footnote.weight(.semibold))
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard(cornerRadius: 18)

                if store.isLoading && store.categories.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading delayed OTA resources…")
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else if let error = store.errorMessage, store.categories.isEmpty {
                    VStack(spacing: 10) {
                        Text(error)
                            .font(.footnote)
                            .foregroundColor(.red)
                            .multilineTextAlignment(.center)
                        Button("Retry") {
                            store.load(force: true)
                        }
                        .glassButtonStyle()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(16)
                    .glassCard(cornerRadius: 18)
                } else {
                    if store.isUsingSnapshot {
                        Label {
                            Text(L("Offline snapshot data. Dates may be outdated; rows without delay data can't be downloaded."))
                                .font(.footnote)
                        } icon: {
                            Image(systemName: "wifi.slash")
                                .foregroundColor(.orange)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassCard(cornerRadius: 18)
                    }
                    if !store.homeCategories.isEmpty {
                        Text(L("Profiles"))
                            .font(.title3.bold())
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    }
                    ForEach(store.homeCategories) { category in
                        DelayedOTACategorySection(category: category, store: store)
                    }
                }

                sourceFooter
            }
            .padding(16)
        }
        .background(GlassBackdrop())
        .onAppear {
            if !UserDefaults.standard.bool(forKey: "guideDontShowAgain") {
                showGuide = true
            }
        }
        .sheet(isPresented: $showGuide) {
            OTAGuideSheet {
                showGuide = false
            } dontShowAgain: {
                UserDefaults.standard.set(true, forKey: "guideDontShowAgain")
                showGuide = false
            }
        }
        .navigationTitle("Delayed OTA")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button {
                    store.load(force: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .glassButtonStyle()
                .accessibilityLabel("Refresh")
            }
            ToolbarItem(placement: .navigationBarTrailing) {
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
        .alert(isPresented: Binding(
            get: { exportError != nil },
            set: { if !$0 { exportError = nil } }
        )) {
            Alert(title: Text("Export Log"),
                  message: Text(exportError ?? ""),
                  dismissButton: .default(Text("OK")) { exportError = nil })
        }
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
        .foregroundColor(.secondary)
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

// MARK: - OTA guide

private struct OTAGuideSteps: View {
    private var steps: [String] {
        [
            L("Delete the \"tvo26 update-block profile\" in Settings > General > VPN & Device Management."),
            L("If you ever used the Zhao Nan permanent update block, cancel it first with the switch in this app."),
            L("Turn on Supervised Mode below, restart the device, then check the top of Settings shows it is supervised."),
            L("Install the matching Delayed OTA profile below on the day you want to update, then check for updates in Settings."),
            L("Before updating, it is recommended to clean up the jailbreak/TrollStore environment to prevent jailbreak detection."),
            L("Only install the update if Settings shows exactly the target version. If it shows a higher version, don't install it."),
            L("If the target version doesn't appear, remove the profile, restart the device, and install the profile again."),
            L("If the version still doesn't appear, try Reset All Settings!"),
            L("After updating, remove the Delayed OTA profile and turn Supervised Mode off. If you have no certificate to remove supervision, you can leave it on; supervision does not affect use."),
            L("TrollStore 3.0 hasn't announced supported versions yet, update with caution! It is confirmed not to support iOS 27."),
            L("No confirmed jailbreak support for iOS 27 yet either. Stay on the lowest iOS 27 version possible and don't update to the latest."),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: 10) {
                    Text("\(index + 1)")
                        .font(.body.bold())
                        .foregroundColor((7...10).contains(index) ? .red : .white)
                        .frame(width: 28, height: 28)
                        .background((7...10).contains(index) ? Color.red.opacity(0.15) : Color.accentColor)
                        .clipShape(Circle())
                        .padding(.top, 1)
                    Text(step)
                        .font(.body)
                        .foregroundColor((7...10).contains(index) ? .red : .secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

private struct OTAGuideCard: View {
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Label(L("TrollStore Delayed OTA Guide, tap to expand"), systemImage: "list.number")
                        .font(.title3.bold())
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 6)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.body.weight(.semibold))
                        .foregroundColor(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())
            .accessibilityLabel(L("TrollStore Delayed OTA Guide, tap to expand"))

            if expanded {
                OTAGuideSteps()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 18)
    }
}

private struct OTAGuideSheet: View {
    let understood: () -> Void
    let dontShowAgain: () -> Void

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    OTAGuideSteps()
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassCard(cornerRadius: 18)

                    HStack(spacing: 12) {
                        Button(L("Got It")) { understood() }
                            .frame(maxWidth: .infinity)
                            .glassButtonStyle()
                        Button(L("Don't Show Again")) { dontShowAgain() }
                            .frame(maxWidth: .infinity)
                            .glassButtonStyle()
                    }
                }
                .padding(16)
            }
            .background(GlassBackdrop())
            .navigationTitle(L("Delayed OTA Steps"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

// MARK: - Device info

private struct DeviceInfoCard: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Model"))
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(DeviceInfo.marketingName)
                    .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(L("System"))
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(DeviceInfo.systemVersionString)
                    .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 18)
    }
}

// MARK: - Countdown

private struct CountdownCard: View {
    @ObservedObject var store: DelayedOTAStore
    @State private var now = Date()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Delayed OTA Deadline", systemImage: "timer")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .center)

            VStack(spacing: 12) {
                ForEach(Array(store.countdownEntries.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 { Divider() }
                    countdownRow(entry, now: now)
                }
                if store.countdownEntries.isEmpty {
                    Text(store.isLoading ? LocalizedStringKey("Loading…") : LocalizedStringKey("No deadline data yet. Pull to refresh."))
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .onReceive(timer) { date in
                now = date
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    @ViewBuilder
    private func countdownRow(_ entry: DelayedOTAEntry, now: Date) -> some View {
        // The countdown on the right is vertically centred against both lines
        // of the left block (version + expiry), not baseline-aligned with the
        // version line only.
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(entry.platform) \(entry.version)")
                        .font(.title3.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if let build = entry.build, !build.isEmpty {
                        Text("(\(build))")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
                if let expiry = entry.expiry {
                    Text("Expires \(formatDateShortTime(expiry))")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            Spacer(minLength: 4)
            Text(remainingText(until: entry.expiry, now: now))
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundColor(remainingColor(until: entry.expiry, now: now))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .layoutPriority(1)
        }
    }

    private func remainingText(until expiry: Date?, now: Date) -> String {
        guard let expiry = expiry else { return "—" }
        let seconds = Int(expiry.timeIntervalSince(now))
        if seconds <= 0 { return L("Expired") }
        let days = seconds / 86400
        let hours = (seconds % 86400) / 3600
        let minutes = (seconds % 3600) / 60
        let secs = seconds % 60
        if days > 0 {
            return String(format: "%d%@ %02d:%02d:%02d", days, L("d"), hours, minutes, secs)
        }
        return String(format: "%02d:%02d:%02d", hours, minutes, secs)
    }

    private func remainingColor(until expiry: Date?, now: Date) -> Color {
        guard let expiry = expiry else { return .secondary }
        let seconds = expiry.timeIntervalSince(now)
        if seconds < 3 * 86400 { return .red }      // expired or under 3 days
        if seconds < 7 * 86400 { return .orange }   // under a week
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
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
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
    @State private var now = Date()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title)
                    .font(.subheadline.weight(.medium))
                if entry.isLatest {
                    Text("Latest available")
                        .font(.caption)
                        .foregroundColor(.green)
                } else if let expiry = entry.expiry {
                    Text("Expires \(formatDateShortTime(expiry))")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                if entry.alternate {
                    Text(entry.platform == "iPadOS"
                         ? L("Minimum requirement iPadOS 14.5")
                         : L("Minimum requirement iOS 14.5"))
                        .font(.caption2)
                        .foregroundColor(.orange)
                }
                if let reason = entry.visibleDownloadUnavailableReason {
                    Text(reason)
                        .font(.caption2)
                        .foregroundColor(.orange)
                }
            }

            Spacer()

            if let expiry = entry.expiry, !entry.isLatest {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(remainingDaysText(until: expiry, now: now))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundColor(expiry.timeIntervalSince(now) < 3 * 86400
                                         ? .red
                                         : (expiry.timeIntervalSince(now) < 7 * 86400 ? .orange : .secondary))
                    Text(remainingTimeText(until: expiry, now: now))
                        .font(.caption2.monospacedDigit())
                        .foregroundColor(.secondary)
                }
                .padding(.trailing, 36)
            }

            if entry.canDownload {
                Button {
                    download()
                } label: {
                    if busy {
                        ProgressView()
                            .frame(width: 32, height: 30)
                    } else {
                        Image(systemName: "arrow.down.circle")
                            .font(.title3)
                            .frame(width: 32, height: 30)
                    }
                }
                .glassButtonStyle()
                .disabled(busy)
                .accessibilityLabel(L("Install"))
                .contextMenu {
                    Button {
                        share()
                    } label: {
                        Label("Share Profile", systemImage: "square.and.arrow.up")
                    }
                }
            } else {
                // Same glass button chrome as the download button (iOS 26+
                // liquid glass) so both icons line up, but disabled so it
                // can't be tapped.
                Button {
                } label: {
                    Image(systemName: "nosign")
                        .font(.title3)
                        .foregroundColor(Color.secondary.opacity(0.5))
                        .frame(width: 32, height: 30)
                }
                .glassButtonStyle()
                .disabled(true)
                .accessibilityLabel(L("Not supported"))
            }
        }
        .padding(.vertical, 8)
        .onReceive(timer) { date in
            now = date
        }
        .sheet(item: $profileURL) { item in
            ShareSheet(items: [item.url])
        }
        .alert(isPresented: Binding(
            get: { profileError != nil },
            set: { if !$0 { profileError = nil } }
        )) {
            Alert(title: Text("Download Profile"),
                  message: Text(profileError ?? ""),
                  dismissButton: .default(Text("OK")) { profileError = nil })
        }
    }

    private func remainingDaysText(until expiry: Date, now: Date) -> String {
        let seconds = Int(expiry.timeIntervalSince(now))
        if seconds <= 0 { return L("Expired") }
        return String(format: "%d%@", seconds / 86400, L("d"))
    }

    private func remainingTimeText(until expiry: Date, now: Date) -> String {
        let seconds = Int(expiry.timeIntervalSince(now))
        if seconds <= 0 { return "" }
        let rest = seconds % 86400
        return String(format: "%02d:%02d:%02d", rest / 3600, (rest % 3600) / 60, rest % 60)
    }

    private func download() {
        // iOS 27 dropped delayed OTA profiles entirely: remind instead of
        // building a profile that can't work.
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
            print("download blocked: iOS 27+ no longer supports delayed OTA profiles")
            AppNotice.shared.show(.ios27Unsupported)
            return
        }
        busy = true
        store.makeProfile(for: entry) { result in
            switch result {
            case .success(let url):
                do {
                    try ProfileInstaller.shared.install(profileAt: url)
                } catch {
                    profileError = describeError(error)
                    print("profile failed for \(entry.title): \(describeError(error))")
                }
            case .failure(let error):
                profileError = describeError(error)
                print("profile failed for \(entry.title): \(describeError(error))")
            }
            busy = false
        }
    }

    private func share() {
        busy = true
        store.makeProfile(for: entry) { result in
            switch result {
            case .success(let url):
                profileURL = ShareItem(url: url)
            case .failure(let error):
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
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else if store.oldCategories.isEmpty {
                    Text(store.errorMessage ?? L("No old version resources yet. Pull to refresh."))
                        .font(.footnote)
                        .foregroundColor(.secondary)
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
                                    .foregroundColor(.primary)
                                Spacer()
                                Text("\(category.entries.count)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(14)
                        .glassCard(cornerRadius: 18)
                    }
                }
            }
            .padding(16)
        }
        .background(GlassBackdrop())
        .navigationTitle("Old Versions")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    store.load(force: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .glassButtonStyle()
                .accessibilityLabel("Refresh")
            }
        }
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
                        .foregroundColor(.secondary)
                    Text("Supervised Mode switch and delayed OTA resources. All other upstream features were removed in this build.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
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
                                .foregroundColor(.primary)
                            Text("t.me/iOS_TrollStore")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right.square")
                            .foregroundColor(.secondary)
                    }
                    .padding(14)
                    .glassCard(cornerRadius: 18)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("How to Use")
                        .font(.headline)
                    Text("Turn on Supervised Mode on the Home tab, restart the device, then download a delayed OTA profile for your target version and install it from Settings. Delayed OTA profiles do not work on iOS 27 and above.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    Text("Don't enable Supervised Mode on a device that is already managed by MDM. Back up your device first.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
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
                        .foregroundColor(.secondary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard()
            }
            .padding(16)
        }
        .background(GlassBackdrop())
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
                    .foregroundColor(.secondary)
            }
            Spacer()
            if let url = url, let link = URL(string: url) {
                Link(destination: link) {
                    Image(systemName: "arrow.up.right.square")
                }
                .accessibilityLabel(name)
            }
        }
    }
}
