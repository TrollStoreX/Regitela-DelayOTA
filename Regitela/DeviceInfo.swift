import Foundation
import Darwin
import UIKit

/// Hardware model identifier and OS version of the running device, shown under
/// the countdown card so users can tell which row applies to them.
enum DeviceInfo {
    /// Hardware identifier, e.g. "iPhone15,3" for iPhone 14 Pro Max.
    static var modelIdentifier: String {
        var info = utsname()
        uname(&info)
        let mirror = Mirror(reflecting: info.machine)
        var identifier = ""
        for child in mirror.children {
            guard let value = child.value as? Int8, value != 0 else { break }
            identifier.append(Character(UnicodeScalar(UInt8(value))))
        }
        if identifier.isEmpty { return UIDevice.current.model }
        return identifier
    }

    /// e.g. "iOS 16.6 (20G75)" / "iPadOS 17.0 (21A329)".
    static var systemVersionString: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let platform = UIDevice.current.userInterfaceIdiom == .pad ? "iPadOS" : "iOS"
        let base = "\(platform) \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        let build = osBuild
        return build.isEmpty ? base : "\(base) (\(build))"
    }

    private static var osBuild: String {
        var size = 0
        guard sysctlbyname("kern.osversion", nil, &size, nil, 0) == 0, size > 0 else { return "" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.osversion", &buffer, &size, nil, 0) == 0 else { return "" }
        return String(cString: buffer)
    }
}
