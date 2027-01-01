import SwiftUI

// An extension for the whole container can't write in ConfigurationProfiles,
// so it's issued for the directory itself.
private let supervisedPlist = ContainerPlist(
    container: "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.configurationprofiles/Library/ConfigurationProfiles",
    relativePath: "CloudConfigurationDetails.plist"
)
private let supervisedKey = "IsSupervised"

private enum SupervisedService {
    static func read() throws -> Bool {
        try supervisedPlist.withAccess {
            let (dict, _) = try supervisedPlist.read()
            return (dict[supervisedKey] as? Bool) ?? false
        }
    }

    static func write(_ enabled: Bool) throws {
        try supervisedPlist.withAccess {
            var (dict, format) = try supervisedPlist.read()
            if enabled {
                dict[supervisedKey] = true
                // Complete the supervision record: some devices show the
                // supervised banner from IsSupervised alone but ignore
                // supervised-only restrictions (the OTA delay becomes
                // 0 days) when the organization name is missing.
                dict["OrganizationName"] = "Telegram 巨魔商店"
                dict["ConfigurationWasApplied"] = true
            } else {
                dict.removeValue(forKey: supervisedKey)
                if dict["OrganizationName"] as? String == "Telegram 巨魔商店" {
                    dict.removeValue(forKey: "OrganizationName")
                }
            }
            do {
                try supervisedPlist.write(dict, format: format)
            } catch {
                throw NSError(domain: "Regitela", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: describeError(error) + "\n" + supervisedPlist.diagnostics()
                ])
            }
        }
        // Read back so the switch only reports the state that actually stuck.
        let actual = try read()
        guard actual == enabled else {
            let expectedText = enabled ? L("ON") : L("OFF")
            let actualText = actual ? L("ON") : L("OFF")
            throw NSError(domain: "Regitela", code: 2, userInfo: [
                NSLocalizedDescriptionKey: String(format: L("Read-back mismatch: expected %@, got %@."), expectedText, actualText)
            ])
        }
    }
}

struct SupervisedCard: View {
    private enum Mode { case unknown, on, off }

    @State private var mode: Mode = .unknown
    @State private var status: String?
    @State private var failed = false
    @State private var busy = false
    @State private var alert: SupervisedAlert?

    private enum SupervisedAlert: String, Identifiable {
        case enabled
        case failed
        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: Binding(
                get: { mode == .on },
                set: { apply($0) }
            )) {
                Label("Supervised Mode", systemImage: "checkmark.shield")
                    .font(.headline)
            }
            .toggleStyle(RGTSwitchToggleStyle())
            .disabled(mode == .unknown || busy)

            HStack(spacing: 8) {
                Text(modeText)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                if busy {
                    ProgressView()
                }
                Spacer()
                Button {
                    refresh()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                        .font(.subheadline)
                }
                .disabled(busy)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(L("If Supervised Mode fails to turn on, sign the app with its Bundle Identifier changed to the certificate ID and install it again."))
                    .font(.footnote)
                    .foregroundColor(.secondary)
                if let preview = URL(string: "https://t.me/TrollStorePro/5851947") {
                    Link(destination: preview) {
                        Label(L("Image preview"), systemImage: "arrow.up.right.square")
                            .font(.footnote.weight(.semibold))
                    }
                }
            }

            if let status = status {
                Text(status)
                    .font(.footnote)
                    .foregroundColor(failed ? .red : .secondary)
            }
        }
        .padding(16)
        .glassCard()
        .onAppear { refresh() }
        .alert(item: $alert) { kind in
            switch kind {
            case .enabled:
                return Alert(
                    title: Text(L("Supervised Mode")),
                    message: Text(L("Supervised Mode is enabled. Restart the device, then install the profile.")),
                    dismissButton: .default(Text(L("Confirm")))
                )
            case .failed:
                return Alert(
                    title: Text(L("Unable to change Supervised Mode")),
                    message: Text(L("Please try signing the app with its Bundle Identifier changed to the certificate ID when installing. Supervision does not affect device use; it only shows text at the top of Settings. If it cannot be turned off, do not use computer software to turn it off, as compatibility issues may cause data loss on the device!")),
                    dismissButton: .default(Text(L("Got It")))
                )
            }
        }
    }

    private var modeText: LocalizedStringKey {
        switch mode {
        case .unknown: return "Unknown"
        case .on: return "ON"
        case .off: return "OFF"
        }
    }

    private func report(_ message: String, failed: Bool) {
        status = message
        self.failed = failed
        print("supervised: " + message)
    }

    private func refresh() {
        guard !busy else { return }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try SupervisedService.read() }
            DispatchQueue.main.async {
                switch result {
                case .success(let enabled):
                    mode = enabled ? .on : .off
                    status = nil
                    failed = false
                    print("supervised: state is \(enabled ? "ON" : "OFF")")
                case .failure(let error):
                    mode = .unknown
                    report(String(format: L("Failed to read: %@"), describeError(error)), failed: true)
                }
                busy = false
            }
        }
    }

    private func apply(_ enabled: Bool) {
        guard !busy, mode != .unknown else { return }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try SupervisedService.write(enabled) }
            // On failure re-read so the switch falls back to the real state.
            var actual: Bool?
            if case .failure = result {
                actual = try? SupervisedService.read()
            }
            DispatchQueue.main.async {
                switch result {
                case .success:
                    mode = enabled ? .on : .off
                    report(enabled
                           ? L("Set to ON. Restart the device, then install the profile.")
                           : L("Set to OFF. Restart the device to apply."),
                           failed: false)
                    if enabled { alert = .enabled }
                case .failure(let error):
                    report(String(format: L("Failed to write: %@"), error.localizedDescription), failed: true)
                    if let actual = actual {
                        mode = actual ? .on : .off
                    } else {
                        mode = .unknown
                    }
                    alert = .failed
                }
                busy = false
            }
        }
    }
}
