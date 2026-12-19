@testable import BigImmich
import Foundation
import ImmichAPI
import Testing

@MainActor
struct MemoryCacheTests {
    private func key(_ id: String) -> AssetID {
        AssetID(rawValue: id)
    }

    @Test func aMissingKeyReturnsNothing() {
        let cache = MemoryCache<AssetID, String>()

        #expect(cache.get(key("absent")) == nil)
    }

    @Test func returnsWhatWasStored() {
        let cache = MemoryCache<AssetID, String>()

        cache.set(key("a"), value: "first")
        cache.set(key("b"), value: "second")

        #expect(cache.get(key("a")) == "first")
        #expect(cache.get(key("b")) == "second")
    }

    @Test func storingAgainReplacesTheValue() {
        let cache = MemoryCache<AssetID, String>()

        cache.set(key("a"), value: "old")
        cache.set(key("a"), value: "new")

        #expect(cache.get(key("a")) == "new")
    }

    @Test func clearRemovesEverything() {
        let cache = MemoryCache<AssetID, String>()
        cache.set(key("a"), value: "first")
        cache.set(key("b"), value: "second")

        cache.clear()

        #expect(cache.get(key("a")) == nil)
        #expect(cache.get(key("b")) == nil)
    }

    /// The cache is a struct that is copied around; every copy must see the same entries.
    @Test func aCopySharesTheSameEntries() {
        let cache = MemoryCache<AssetID, String>()
        let copy = cache

        cache.set(key("a"), value: "stored through the original")
        #expect(copy.get(key("a")) == "stored through the original")

        copy.clear()
        #expect(cache.get(key("a")) == nil)
    }

    @Test func twoCachesDoNotShareEntries() {
        let first = MemoryCache<AssetID, String>()
        let second = MemoryCache<AssetID, String>()

        first.set(key("a"), value: "only in the first")

        #expect(second.get(key("a")) == nil)
    }

    @Test func aCountLimitDropsOlderEntries() {
        let cache = MemoryCache<AssetID, Int>(countLimit: 2)

        for index in 0 ..< 10 {
            cache.set(key("asset-\(index)"), value: index)
        }

        let indices: [Int] = Array(0 ..< 10)
        let kept = indices.filter { index in cache.get(key("asset-\(index)")) != nil }
        #expect(kept.count <= 2)
        #expect(cache.get(key("asset-9")) == 9)
    }

    @Test func withoutALimitEverythingIsKept() {
        let cache = MemoryCache<AssetID, Int>()
        let indices: [Int] = Array(0 ..< 500)

        for index in indices {
            cache.set(key("asset-\(index)"), value: index)
        }

        let kept = indices.filter { index in cache.get(key("asset-\(index)")) == index }
        #expect(kept.count == 500)
    }
}

@MainActor
struct CustomStringKeyTests {
    @Test func keysWithTheSameStringAreEqualAndHashAlike() {
        let first = CustomStringKey(AssetID(rawValue: "asset"))
        let second = CustomStringKey(AssetID(rawValue: "asset"))

        #expect(first.isEqual(second))
        #expect(first.hash == second.hash)
    }

    @Test func keysWithDifferentStringsAreNotEqual() {
        let first = CustomStringKey(AssetID(rawValue: "asset-1"))
        let second = CustomStringKey(AssetID(rawValue: "asset-2"))

        #expect(!first.isEqual(second))
    }

    @Test func aKeyIsNotEqualToSomethingThatIsNotAKey() {
        let key = CustomStringKey(AssetID(rawValue: "asset"))

        #expect(!key.isEqual("asset" as NSString))
        #expect(!key.isEqual(nil))
    }
}
