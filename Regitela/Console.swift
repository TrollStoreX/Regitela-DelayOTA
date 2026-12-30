import Foundation
import Combine

final class Console: ObservableObject {
    @Published private(set) var output = ""

    private var pipe: Pipe?
    private var originalOut: Int32 = 0

    func start() {
        // Redirecting stdout twice would leave originalOut on a dead pipe (SIGPIPE).
        guard pipe == nil else { return }
        signal(SIGPIPE, SIG_IGN)

        let newPipe = Pipe()
        pipe = newPipe
        originalOut = dup(STDOUT_FILENO)

        dup2(newPipe.fileHandleForWriting.fileDescriptor, STDOUT_FILENO)
        setvbuf(stdout, nil, _IONBF, 0)

        newPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }

            if let self {
                data.withUnsafeBytes { rawBuffer in
                    _ = write(self.originalOut, rawBuffer.baseAddress, data.count)
                }
            }

            if let string = String(data: data, encoding: .utf8), !string.isEmpty {
                DispatchQueue.main.async {
                    self?.output += string
                }
            }
        }

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        print("Delayed OTA \(version) (\(build))")
        print("system: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        print("app group: \(accessibleGroup ?? "none")")
        if isUnsandboxed {
            print("sandbox: none, extensions not needed")
        }
    }

    /// Writes the current log to a shareable .txt file in Documents and
    /// returns its URL. A fresh timestamped file is created on every export.
    func exportFile() throws -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let name = "DelayedOTA-log-\(formatter.string(from: Date())).txt"

        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = documents.appendingPathComponent(name)

        let header = """
        Delayed OTA log
        Exported: \(Date().formatted(date: .abbreviated, time: .standard))
        System: \(ProcessInfo.processInfo.operatingSystemVersionString)

        """
        try (header + output).write(to: url, atomically: true, encoding: .utf8)
        print("log exported: \(name)")
        return url
    }
}
