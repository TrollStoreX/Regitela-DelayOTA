import SwiftUI

// An extension for the whole container can't write in ConfigurationProfiles,
// so it's issued for the directory itself.
private let supervisedPlist = ContainerPlist(
    container: "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.configurationprofiles/Library/ConfigurationProfiles",
    relativePath: "CloudConfigurationDetails.plist"
)
private let supervisedKey = "IsSupervised"

private enum SupervisedService {
    nonisolated static func read() throws -> Bool {
        try supervisedPlist.withAccess {
            let (dict, _) = try supervisedPlist.read()
            return (dict[supervisedKey] as? Bool) ?? false
        }
    }

    nonisolated static func write(_ enabled: Bool) throws {
        try supervisedPlist.withAccess {
            var (dict, format) = try supervisedPlist.read()
            if enabled {
                dict[supervisedKey] = true
            } else {
                dict.removeValue(forKey: supervisedKey)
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
            let expectedText = enabled ? String(localized: "ON") : String(localized: "OFF")
            let actualText = actual ? String(localized: "ON") : String(localized: "OFF")
            throw NSError(domain: "Regitela", code: 2, userInfo: [
                NSLocalizedDescriptionKey: String(localized: "Read-back mismatch: expected \(expectedText), got \(actualText).")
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

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: Binding(
                get: { mode == .on },
                set: { apply($0) }
            )) {
                Label("Supervised Mode", systemImage: "checkmark.shield")
                    .font(.headline)
            }
            .disabled(mode == .unknown || busy)

            HStack(spacing: 8) {
                Text(modeText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if busy {
                    ProgressView()
                        .controlSize(.small)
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

            Text("Don't use this if the device is already managed by MDM. A setup screen may appear after the next respring or reboot. Quit the Settings app to apply.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            if let status {
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(failed ? .red : .secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(16)
        .glassCard()
        .task { refresh() }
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
        Task {
            do {
                let enabled = try await Task.detached(priority: .userInitiated) {
                    try SupervisedService.read()
                }.value
                mode = enabled ? .on : .off
                status = nil
                failed = false
                print("supervised: state is \(enabled ? "ON" : "OFF")")
            } catch {
                mode = .unknown
                report(String(localized: "Failed to read: \(describeError(error))"), failed: true)
            }
            busy = false
        }
    }

    private func apply(_ enabled: Bool) {
        guard !busy, mode != .unknown else { return }
        busy = true
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try SupervisedService.write(enabled)
                }.value
                mode = enabled ? .on : .off
                report(enabled
                       ? String(localized: "Set to ON. Quit the Settings app to apply.")
                       : String(localized: "Set to OFF. Quit the Settings app to apply."),
                       failed: false)
            } catch {
                report(String(localized: "Failed to write: \(error.localizedDescription)"), failed: true)
                // Re-read so the switch falls back to the real state.
                if let actual = try? await Task.detached(priority: .userInitiated, operation: {
                    try SupervisedService.read()
                }).value {
                    mode = actual ? .on : .off
                } else {
                    mode = .unknown
                }
            }
            busy = false
        }
    }
}
