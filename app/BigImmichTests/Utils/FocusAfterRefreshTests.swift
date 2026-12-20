@testable import BigImmich
import Testing

@MainActor
struct FocusAfterRefreshTests {
    @Test func theNextItemTakesOver() {
        #expect(FocusAfterRefresh.successor(of: "b", in: ["a", "b", "c"], remaining: ["a", "c"]) == "c")
        #expect(FocusAfterRefresh.successor(of: "a", in: ["a", "b", "c"], remaining: ["b", "c"]) == "b")
    }

    @Test func theNextItemStillThereTakesOverWhenSeveralAreRemoved() {
        #expect(FocusAfterRefresh.successor(of: "a", in: ["a", "b", "c"], remaining: ["c"]) == "c")
    }

    @Test func thePreviousItemTakesOverWhenNothingFollows() {
        #expect(FocusAfterRefresh.successor(of: "c", in: ["a", "b", "c"], remaining: ["a", "b"]) == "b")
        #expect(FocusAfterRefresh.successor(of: "b", in: ["a", "b", "c"], remaining: ["a"]) == "a")
    }

    @Test func itemsAddedByTheRefreshDoNotTakeOverFromANeighbour() {
        #expect(FocusAfterRefresh.successor(of: "b", in: ["a", "b", "c"], remaining: ["new", "a", "c"]) == "c")
    }

    @Test func theFirstItemTakesOverWhenNoNeighbourIsLeft() {
        #expect(FocusAfterRefresh.successor(of: "a", in: ["a", "b"], remaining: ["new", "other"]) == "new")
    }

    @Test func nothingTakesOverInAnEmptyList() {
        #expect(FocusAfterRefresh.successor(of: "a", in: ["a"], remaining: [String]()) == nil)
    }
}
