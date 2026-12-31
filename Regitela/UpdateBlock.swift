import SwiftUI
import Darwin

// Block / unblock OTA updates the TrollStore way: lock an empty
// /var/MobileSoftwareUpdate/MobileAsset/AssetsV2 with the system immutable
// flag so softwareupdated can't download assets into it. Turning the switch
// off clears the flags again for users who blocked updates before.
// Needs the unsandboxed (TrollStore / jailbreak) install and root.
private enum UpdateBlockService {
    static let mobileAsset = "/var/MobileSoftwareUpdate/MobileAsset"
    static let assetsV2 = "/var/MobileSoftwareUpdate/MobileAsset/AssetsV2"
    private static let daemons = [
        "softwareupdateservicesd",
        "softwareupdated",
        "com.apple.MobileSoftwareUpdate.CleanupPreparePathService",
        "Preferences",
    ]
    // schg / uchg and friends
    private static let lockFlags: UInt32 = 0x00020000 | 0x00040000 | 0x00000002 | 0x00000004

    static func isBlocked() -> Bool {
        // Check MobileAsset itself and its immediate children too, not just
        // AssetsV2: users who blocked updates with another method may have
        // lock flags elsewhere, and the switch must still show ON so they
        // can turn it off to cancel that previous block.
        func hasLockFlags(_ path: String) -> Bool {
            var st = stat()
            guard lstat(path, &st) == 0 else { return false }
            return st.st_flags & 0x00060000 != 0 // schg / sappend only
        }
        if hasLockFlags(mobileAsset) || hasLockFlags(assetsV2) { return true }
        let children = (try? FileManager.default.contentsOfDirectory(atPath: mobileAsset)) ?? []
        return children.contains { hasLockFlags(mobileAsset + "/" + $0) }
    }

    static func setBlocked(_ blocked: Bool) throws {
        if getuid() != 0 { setuid(0) }
        print("update block: uid \(getuid()) target \(blocked ? "on" : "off")")
        if blocked { killDaemons() }
        clearFlagsRecursively(mobileAsset)

        let fm = FileManager.default
        if blocked {
            try? fm.removeItem(atPath: assetsV2)
            try fm.createDirectory(atPath: assetsV2, withIntermediateDirectories: true)
            chmod(assetsV2, 0o777)
            chown(assetsV2, 501, 501) // mobile:mobile
            guard chflags(assetsV2, 0x00020000) == 0 else {
                throw posixError("chflags schg")
            }
        } else {
            // Cancel: chflags -R noschg,noschange,nosimmutable MobileAsset/
            clearFlagsRecursively(mobileAsset)
        }
        if blocked { killDaemons() }

        let actual = isBlocked()
        print("update block: read-back \(actual ? "blocked" : "unblocked")")
        guard actual == blocked else {
            throw NSError(domain: "Regitela", code: 3, userInfo: [
                NSLocalizedDescriptionKey: String(format: L("Read-back mismatch: expected %@, got %@."),
                                                  blocked ? L("ON") : L("OFF"),
                                                  actual ? L("ON") : L("OFF"))
            ])
        }
    }

    private static func killDaemons() {
        for name in daemons {
            var pid: pid_t = 0
            let argv: [UnsafeMutablePointer<CChar>?] = [strdup("killall"), strdup("-9"), strdup(name), nil]
            defer { argv.forEach { free($0) } }
            if posix_spawn(&pid, "/usr/bin/killall", nil, nil, argv, nil) == 0 {
                var status: Int32 = 0
                waitpid(pid, &status, 0)
            }
        }
    }

    private static func clearFlagsRecursively(_ root: String) {
        func clear(_ path: String) {
            var st = stat()
            guard lstat(path, &st) == 0 else { return }
            let cleaned = st.st_flags & ~lockFlags
            if cleaned != st.st_flags { chflags(path, cleaned) }
        }
        clear(root)
        if let enumerator = FileManager.default.enumerator(atPath: root) {
            for case let name as String in enumerator {
                clear(root + "/" + name)
            }
        }
    }

    private static func posixError(_ what: String) -> NSError {
        let code = errno
        return NSError(domain: "Regitela.posix", code: Int(code), userInfo: [
            NSLocalizedDescriptionKey: "\(what) failed: \(String(cString: strerror(code))) (errno \(code), uid \(getuid()))"
        ])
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
                DispatchQueue.main.async {
                    busy = false
                    blocked = UpdateBlockService.isBlocked()
                    failed = true
                    status = String(format: L("Failed: %@"), describeError(error))
                }
            }
        }
    }
}
