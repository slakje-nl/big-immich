@testable import BigImmich
import Testing
import UIKit

@MainActor
struct RemoteControlTests {
    private let controls: [RemoteControl] = [.up, .down, .left, .right, .back, .playPause]

    @Test func everyControlHasItsOwnIcon() {
        #expect(Set(controls.map(\.icon)).count == controls.count)
    }

    /// A misspelt symbol name renders as an empty space, without any error.
    @Test func everyControlIconIsAnExistingSymbol() {
        for control in controls {
            #expect(UIImage(systemName: control.icon) != nil, "\(control) uses a missing symbol: \(control.icon)")
        }
    }
}
