import SwiftUI

/// tvOS suspends the app on the Home Screen instead of ending it, so a screen that loads
/// only when it appears would keep showing what it fetched before.
private struct OnReturnFromBackground: ViewModifier {
    let action: () async -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var wasInBackground = false
    @State private var returns = 0

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    wasInBackground = true
                } else if phase == .active, wasInBackground {
                    // The phase also goes inactive and back for a system overlay; that does not count.
                    wasInBackground = false
                    returns += 1
                }
            }
            .task(id: returns) {
                guard returns > 0 else { return }
                await action()
            }
    }
}

extension View {
    func onReturnFromBackground(perform action: @escaping () async -> Void) -> some View {
        modifier(OnReturnFromBackground(action: action))
    }
}
