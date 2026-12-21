@testable import BigImmich
import Testing
import UIKit

@MainActor
struct SettingsCategoryTests {
    /// The sidebar lists the categories in declaration order and up/down step through them.
    @Test func categoriesAreListedInSidebarOrder() {
        #expect(
            SettingsCategory.allCases
                == [.connection, .slideshow, .controls, .homeScreen, .performance, .diagnostics, .about]
        )
    }

    @Test func everyCategoryHasItsTitle() {
        #expect(
            SettingsCategory.allCases.map(\.title)
                == ["Connection", "Slideshow", "Controls", "Home Screen", "Performance", "Diagnostics", "About"]
        )
    }

    @Test func everyCategoryIsIdentifiedByItsRawValue() {
        #expect(SettingsCategory.allCases.allSatisfy { $0.id == $0.rawValue })
        #expect(Set(SettingsCategory.allCases.map(\.id)).count == SettingsCategory.allCases.count)
    }

    /// A misspelt symbol name renders as an empty space, without any error.
    @Test func everyCategoryIconIsAnExistingSymbol() {
        for category in SettingsCategory.allCases {
            #expect(UIImage(systemName: category.icon) != nil, "\(category) uses a missing symbol: \(category.icon)")
        }
    }
}
