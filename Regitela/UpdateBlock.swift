import SwiftUI
import Darwin

// Block / unblock OTA updates the chflags way (see chflags_trollhelper/disable_updates.md):
// lock an empty /var/MobileSoftwareUpdate/MobileAsset/AssetsV2 with the system
// immutable flags so the update daemons can't download assets into it.
//
// The app itself runs as mobile (uid 501) even when installed with TrollStore, so
// chflags(SF_IMMUTABLE) / killall of root daemons can't work in-process. Every
// mutating step is therefore run through a child process started with the
// TrollStore persona spawn attributes (uid 0 / gid 0, needs the
// com.apple.private.persona-mgmt entitlement), i.e. the same mechanism
// TrollStore's own spawnRoot() uses.
private enum UpdateBlockService {
    static let mobileAsset = "/var/MobileSoftwareUpdate/MobileAsset"
    static let assetsV2 = "/var/MobileSoftwareUpdate/MobileAsset/AssetsV2"
    private static let daemons = [
        "softwareupdateservicesd",
        "softwareupdated",
        "com.apple.MobileSoftwareUpdate.CleanupPreparePathService",
        "Preferences",
    ]
    // SF_IMMUTABLE | SF_APPEND | UF_IMMUTABLE | UF_APPEND
    private static let lockFlags: UInt32 = 0x00020000 | 0x00040000 | 0x00000002 | 0x00000004

    // MARK: - State

    static func isBlocked() -> Bool {
        // Look at MobileAsset itself, AssetsV2 and MobileAsset's direct children:
        // another tool may have locked them (with SF_* or UF_* flags), and the
        // switch must still show ON so it can be turned off again.
        func flags(of path: String) -> UInt32? {
            var st = stat()
            guard lstat(path, &st) == 0 else { return nil }
            return st.st_flags
        }
        if let f = flags(of: assetsV2), f & lockFlags != 0 { return true }
        if let f = flags(of: mobileAsset), f & lockFlags != 0 { return true }
        let children = (try? FileManager.default.contentsOfDirectory(atPath: mobileAsset)) ?? []
        return children.contains { name in
            guard let f = flags(of: mobileAsset + "/" + name) else { return false }
            return f & lockFlags != 0
        }
    }

    static func describeState() -> String {
        func describe(_ path: String) -> String {
            var st = stat()
            let name = (path as NSString).lastPathComponent
            guard lstat(path, &st) == 0 else { return "\(name): stat failed (errno \(errno))" }
            return "\(name): uid \(st.st_uid) gid \(st.st_gid) mode \(String(st.st_mode & 0o7777, radix: 8)) flags 0x\(String(st.st_flags, radix: 16))"
        }
        return [describe(mobileAsset), describe(assetsV2),
                "app uid \(getuid()) euid \(geteuid())"].joined(separator: "\n")
    }

    // MARK: - Apply

    struct StepResult {
        let command: String
        let status: Int32
        let output: String
    }

    static func setBlocked(_ blocked: Bool) throws {
        let lockPrefix = "export PATH=/usr/bin:/bin:/usr/sbin:/sbin; "
        print("update block: uid \(getuid()) euid \(geteuid()) target \(blocked ? "on" : "off")")

        var transcript: [String] = []
        var failure: StepResult?

        func run(_ command: String, fatal: Bool) {
            let result = runRoot(lockPrefix + command)
            let line = "$ \(command) → \(result.status == Int32.min ? "spawn error \(result.spawnError)" : "exit \(result.status)")"
            transcript.append(line)
            if !result.output.isEmpty {
                transcript.append(result.output.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            print("update block: " + line)
            if !result.output.isEmpty {
                print("update block: " + result.output.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            if fatal && (result.status != 0 || result.spawnError != 0) && failure == nil {
                failure = StepResult(command: command, status: result.status, output: result.output)
            }
        }

        // 1. Stop the update daemons first so they don't hold the folder open.
        run(killCommand(), fatal: false)

        if blocked {
            // 2. Reference: chflags -R noschg,noschange,nosimmutable MobileAsset/
            run("chflags -R noschg,noschange,nosimmutable '\(mobileAsset)/'", fatal: false)
            // 3. Reference: rm -rf AssetsV2 && mkdir -p AssetsV2
            run("rm -rf '\(assetsV2)'", fatal: true)
            run("mkdir -p '\(assetsV2)'", fatal: true)
            // 4. chmod -R 0777 && chown -R mobile:mobile
            run("chmod -R 0777 '\(assetsV2)'", fatal: true)
            run("chown -R 501:501 '\(assetsV2)'", fatal: true)
            // 5. chflags schg,schange,simmutable AssetsV2
            run("chflags schg,schange,simmutable '\(assetsV2)'", fatal: true)
        } else {
            // Cancel: chflags -R noschg,noschange,nosimmutable MobileAsset/
            run("chflags -R noschg,noschange,nosimmutable '\(mobileAsset)/'", fatal: true)
        }

        // 6. Stop the daemons again so they re-read the folder state.
        run(killCommand(), fatal: false)

        if let failure = failure {
            let detail = failure.output.trimmingCharacters(in: .whitespacesAndNewlines)
            let text = String(format: L("Failed: %@"), "\(failure.command) → exit \(failure.status)"
                              + (detail.isEmpty ? "" : "\n\(detail)")
                              + "\n" + describeState())
            throw NSError(domain: "Regitela.updateblock", code: Int(failure.status), userInfo: [
                NSLocalizedDescriptionKey: text
            ])
        }

        // Read back (as mobile; the app is unsandboxed) so the switch only
        // reports the state that actually stuck.
        let actual = isBlocked()
        print("update block: read-back \(actual ? "blocked" : "unblocked")")
        guard actual == blocked else {
            throw NSError(domain: "Regitela.updateblock", code: 3, userInfo: [
                NSLocalizedDescriptionKey: String(format: L("Read-back mismatch: expected %@, got %@."),
                                                  blocked ? L("ON") : L("OFF"),
                                                  actual ? L("ON") : L("OFF"))
                    + "\n" + describeState()
            ])
        }
    }

    private static func killCommand() -> String {
        // killall reports an error when a daemon isn't running; that's fine.
        "for n in \(daemons.joined(separator: " ")); do killall -9 \"$n\" >/dev/null 2>&1; done; exit 0"
    }

    private static func runRoot(_ command: String) -> (status: Int32, spawnError: Int32, output: String) {
        let result = rgt_spawn_root("/bin/sh", ["-c", command])
        let spawnError = (result["spawnError"] as? NSNumber)?.int32Value ?? -1
        let status = (result["status"] as? NSNumber)?.int32Value ?? -1
        let out = (result["stdout"] as? String) ?? ""
        let err = (result["stderr"] as? String) ?? ""
        let merged = [out, err].filter { !$0.isEmpty }.joined(separator: "\n")
        if spawnError != 0 {
            return (Int32.min, spawnError, merged.isEmpty ? "posix_spawn failed (\(spawnError))" : merged)
        }
        return (status, 0, merged)
    }
}

struct UpdateBlockCard: View {
    @State private var blocked = false
    @State private var busy = false
    @State private var status: String?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: Binding(
                get: { blocked },
                set: { apply($0) }
            )) {
                Label(L("TrollStore Permanent Update Block (Zhao Nan Method)"), systemImage: "arrow.down.circle.dotted")
                    .font(.headline)
            }
            .disabled(busy)

            Text(L("Locks the update asset folder so iOS can't download updates. Turn it off to cancel a previous block. TrollStore / jailbreak install only."))
                .font(.footnote)
                .foregroundColor(.secondary)

            if let status = status {
                Text(status)
                    .font(.footnote)
                    .foregroundColor(failed ? .red : .secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 18)
        .onAppear { blocked = UpdateBlockService.isBlocked() }
    }

    private func apply(_ target: Bool) {
        busy = true
        status = nil
        failed = false
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try UpdateBlockService.setBlocked(target)
                DispatchQueue.main.async {
                    busy = false
                    blocked = target
                    status = target ? L("Updates blocked.") : L("Update block removed.")
                }
            } catch {
                let message = describeError(error)
                let actual = UpdateBlockService.isBlocked()
                DispatchQueue.main.async {
                    busy = false
                    blocked = actual
                    failed = true
                    status = message
                }
            }
        }
    }
}
