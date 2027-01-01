import SwiftUI

/// Switch drawn entirely with SwiftUI shapes.
///
/// SwiftUI's default ToggleStyle creates a UISwitch. On iOS 16 the UISwitch
/// draws its on/off images through UIKit's styled-symbol pipeline
/// (CUICatalog -> CUIShapeEffectStack.sharedCIContext -> CIContext -> CI::GLContext),
/// which crashes with a NULL function call on some jailbroken / RootHide
/// environments (EXC_BAD_ACCESS at 0x0 in CI::GLContext::GLContext).
/// This style never creates a UISwitch, a UIImageView or a styled symbol
/// image, so it can't reach that code path.
struct RGTSwitchToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(alignment: .center, spacing: 12) {
                configuration.label
                    .frame(maxWidth: .infinity, alignment: .leading)

                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(configuration.isOn ? Color.accentColor : Color.secondary.opacity(0.35))
                        .frame(width: 51, height: 31)
                    Circle()
                        .fill(Color.white)
                        .shadow(color: Color.black.opacity(0.15), radius: 1.5, x: 0, y: 1)
                        .frame(width: 27, height: 27)
                        .padding(2)
                }
                .animation(.easeInOut(duration: 0.15))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }
}
