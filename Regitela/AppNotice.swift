import Combine
import Foundation
import SwiftUI
import UIKit

/// Small SwiftUI overlay notices (drawn like SupervisionDialog, since the
/// system Alert does not show up in this app / environment).
final class AppNotice: ObservableObject {
    enum Kind {
        /// Tapping the download button on iOS 27+: delayed OTA is gone.
        case ios27Unsupported
    }

    static let shared = AppNotice()
    static let ios27GuideURL = URL(string: "https://t.me/iOS_TrollStore/8716")!

    @Published var kind: Kind?

    private init() {}

    func show(_ kind: Kind) {
        print("app notice: show \(kind)")
        if Thread.isMainThread {
            self.kind = kind
        } else {
            DispatchQueue.main.async { self.kind = kind }
        }
    }

    func dismiss() {
        if Thread.isMainThread {
            self.kind = nil
        } else {
            DispatchQueue.main.async { self.kind = nil }
        }
    }

    func openGuide() {
        UIApplication.shared.open(Self.ios27GuideURL)
        dismiss()
    }
}

struct AppNoticeView: View {
    let kind: AppNotice.Kind
    let onOpen: () -> Void
    let onCancel: () -> Void

    private var message: String {
        switch kind {
        case .ios27Unsupported:
            return L("iOS 27 no longer supports this delayed update method. Use the MDM delay update method instead.")
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                Text(L("Not supported"))
                    .font(.headline)
                    .multilineTextAlignment(.center)
                Text(message)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: onOpen) {
                    Text(L("Open Link"))
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.accentColor.opacity(0.16))
                        )
                }
                .buttonStyle(PlainButtonStyle())

                Button(action: onCancel) {
                    Text(L("Cancel"))
                        .font(.body)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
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
