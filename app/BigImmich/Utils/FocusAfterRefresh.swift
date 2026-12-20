import Foundation

enum FocusAfterRefresh {
    /// The next surviving item usually lands where the lost one was, so the highlight stays
    /// put; with none after it, the closest one before it.
    static func successor<ID: Equatable>(of lost: ID, in old: [ID], remaining: [ID]) -> ID? {
        guard let position = old.firstIndex(of: lost) else { return remaining.first }
        if let next = old[(position + 1)...].first(where: remaining.contains) {
            return next
        }
        return old[..<position].last(where: remaining.contains) ?? remaining.first
    }
}
