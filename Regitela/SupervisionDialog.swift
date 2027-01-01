import Combine
import SwiftUI

/// Presenter for the supervision dialogs.
///
/// A plain SwiftUI overlay is used instead of the SwiftUI/UIKit alert: on
/// iOS 27 the system alert did not show up at all in this app, while an
/// in-hierarchy overlay always renders (same reasoning as the custom switch
/// that replaced UISwitch).
final class SupervisionDialog: ObservableObject {
    enum Kind {
        case enabled
        case failed
    }

    static let shared = SupervisionDialog()
    @Published var kind: Kind?

    private init() {}

    func show(_ kind: Kind) {
        print("supervised dialog: show \(kind == .enabled ? "enabled" : "failed")")
        if Thread.isMainThread {
            self.kind = kind
        } else {
            DispatchQueue.main.async { self.kind = kind }
        }
    }

    func dismiss() {
        print("supervised dialog: dismiss")
        if Thread.isMainThread {
            self.kind = nil
        } else {
            DispatchQueue.main.async { self.kind = nil }
        }
    }
}

struct SupervisionDialogView: View {
    let kind: SupervisionDialog.Kind
    let dismiss: () -> Void

    private var title: String {
        switch kind {
        case .enabled: return L("Supervised Mode")
        case .failed: return L("Unable to change Supervised Mode")
        }
    }

    private var message: String {
        switch kind {
        case .enabled:
            return L("Supervised Mode is enabled. Restart the device, then install the profile.")
        case .failed:
            return L("Please try signing the app with its Bundle Identifier changed to the certificate ID when installing. Supervision does not affect device use; it only shows text at the top of Settings. If it cannot be turned off, do not use computer software to turn it off, as compatibility issues may cause data loss on the device!")
        }
    }

    private var buttonTitle: String {
        switch kind {
        case .enabled: return L("Confirm")
        case .failed: return L("Got It")
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                Text(title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                Text(message)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: dismiss) {
                    Text(buttonTitle)
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.accentColor.opacity(0.16))
                        )
                }
                .buttonStyle(PlainButtonStyle())
            }
            .padding(20)
            .frame(maxWidth: 300)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(.secondarySystemBackground))
            )
            .shadow(color: Color.black.opacity(0.25), radius: 20, x: 0, y: 8)
        }
    }
}
