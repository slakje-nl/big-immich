import Foundation

/// Where the focus goes when a refresh removes the item it was on.
enum FocusAfterRefresh {
    /// The item that takes over from `lost`: the next one of the old list that is still there,
    /// since it usually lands in the position the lost one had, so the highlight stays where
    /// the viewer was looking; with none after it, the closest one before it.
    static func successor<ID: Equatable>(of lost: ID, in old: [ID], remaining: [ID]) -> ID? {
        guard let position = old.firstIndex(of: lost) else { return remaining.first }
        if let next = old[(position + 1)...].first(where: remaining.contains) {
            return next
        }
        return old[..<position].last(where: remaining.contains) ?? remaining.first
    }
}
