import Foundation
import Network
import UIKit

/// iOS does not let an app install a configuration profile directly.
/// The closest system flow is opening the profile URL in Safari, which
/// shows the "download configuration profile" prompt and then guides
/// the user to Settings to finish installing. To do that without a
/// remote server, serve the generated profile once over localhost.
@MainActor
final class ProfileInstaller {
    static let shared = ProfileInstaller()

    private var listener: NWListener?
    private var profileData = Data()
    private var fileName = "DelayedOTA.mobileconfig"
    private var stopWorkItem: DispatchWorkItem?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    func install(profileAt url: URL) throws {
        profileData = try Data(contentsOf: url)
        // Keep serving briefly after Safari comes to the foreground.
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "ProfileInstaller") { [weak self] in
            Task { @MainActor in self?.stop() }
        }
        fileName = url.lastPathComponent
        stop()

        let listener = try NWListener(using: .tcp)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in
                self?.handle(connection)
            }
        }
        listener.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                switch state {
                case .ready:
                    guard let port = listener.port else { return }
                    let target = URL(string: "http://127.0.0.1:\(port.rawValue)/\(self.fileName)")!
                    print("profile installer: serving \(self.fileName) on port \(port.rawValue)")
                    UIApplication.shared.open(target)
                    self.scheduleStop()
                case .failed(let error):
                    print("profile installer failed: \(error)")
                    self.stop()
                default:
                    break
                }
            }
        }
        listener.start(queue: .main)
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: .main)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] _, _, _, _ in
            guard let self else {
                connection.cancel()
                return
            }
            var response = Data()
            let header = """
            HTTP/1.1 200 OK\r
            Content-Type: application/x-apple-aspen-config\r
            Content-Disposition: attachment; filename="\(self.fileName)"\r
            Content-Length: \(self.profileData.count)\r
            Connection: close\r
            \r

            """
            response.append(Data(header.utf8))
            response.append(self.profileData)
            connection.send(content: response, completion: .contentProcessed { _ in
                connection.cancel()
            })
            self.scheduleStop()
        }
    }

    private func scheduleStop() {
        stopWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.stop() }
        }
        stopWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 180, execute: work)
    }

    private func stop() {
        if backgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
        stopWorkItem?.cancel()
        stopWorkItem = nil
        listener?.cancel()
        listener = nil
    }
}
