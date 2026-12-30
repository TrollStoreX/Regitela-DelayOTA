import Foundation

// Supervised Mode only needs access to the ConfigurationProfiles container.
// The route order matches upstream Regitela 1.2.0 for that one path:
// hotd0g first, then the iOS 26 geod route / worse_query as a fallback.
let accessibleGroup: String? = worse_query_group()

// Installed without a sandbox (for example from a jailbreak package):
// direct access needs no sandbox extension.
let isUnsandboxed = (try? FileManager.default.contentsOfDirectory(
    atPath: "/private/var/containers/Shared/SystemGroup")) != nil

private let unsandboxedHandle = Int64.max
private let geodHandleBase: Int64 = 0x4000000000
// hotd0g grants are process-wide with no release, so one sentinel covers them.
private let hotdogHandle: Int64 = 0x6000000000

private let hotdogSystemGroup: Bool = {
    let v = ProcessInfo.processInfo.operatingSystemVersion
    if v.majorVersion == 27 { return v.minorVersion <= 4 }
    return v.majorVersion >= 15 && v.majorVersion <= 26
}()

func issueSandboxExtension(for path: String) -> Int64 {
    if isUnsandboxed {
        return unsandboxedHandle
    }

    // siriactionsd holds the configurationprofiles group, so the plain-path
    // hotd0g route reaches it without the kernel unlock.
    if hotdogSystemGroup && path.contains("/systemgroup.com.apple.configurationprofiles") {
        let hd = issueHotdogExtension(for: path)
        if hd > 0 { return hd }
        print("hotd0g route failed, trying fallback")
    }

    return issueUserspaceExtension(for: path)
}

// Lazy global: set once, safe from any thread.
private let hotdogLogger: Void = hd_set_logger({ (_: UnsafeMutableRawPointer?, msg: UnsafePointer<CChar>?) in
    if let msg { print("hotd0g: " + String(cString: msg)) }
})

private func issueHotdogExtension(for path: String) -> Int64 {
    _ = hotdogLogger
    guard (hd_connect()["ok"] as? Bool) == true else {
        print("hotd0g connect failed")
        return -6
    }
    let result = hd_grant_path(path)
    if (result["ok"] as? Bool) == true {
        print("access via hotd0g: \(path)")
        return hotdogHandle
    }
    print("hotd0g grant failed: \(result["stage"] ?? "?") \(result["detail"] ?? "")")
    return -6
}

private func issueUserspaceExtension(for path: String) -> Int64 {
    // iOS 26 can't reach SystemGroup via an App Group; use the geod route.
    if ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 26
        && path.contains("/containers/Shared/SystemGroup") {
        let handle = geod_query(path)
        print("geod handle: \(handle)")
        if handle >= geodHandleBase {
            print("geod granted path: \(geod_last_path() ?? "unknown")")
        }
        return handle
    }

    guard let group = accessibleGroup else {
        print("no accessible app group! (check the app group entitlement)")
        return -1
    }

    let handle = worse_query(path, group, false, false)
    switch handle {
    case -1:
        print("failed to access group!")
    case -2:
        print("failed to resolve functions!")
    case -3:
        print("failed to create query!")
    case -4:
        print("failed to create symlink!")
    case -5:
        print("query rejected!")
    case -6:
        print("kernel refused extension issue!")
    case -255:
        print("target doesn't exist!")
    default:
        print("handle: \(handle)")
    }
    return handle
}

func releaseSandboxExtension(_ handle: Int64) {
    if handle < 0 {
        print("sandbox extension hasn't been consumed!")
        return
    }
    if handle == unsandboxedHandle || handle == hotdogHandle {
        return // direct access / process-wide grant; nothing to release
    }
    if handle >= geodHandleBase {
        geod_release(handle)
        print("released geod extension!")
        return
    }
    worse_query_release(handle)
    print("released sandbox extension!")
}
