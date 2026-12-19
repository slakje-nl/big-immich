@testable import BigImmich
import Foundation
import Testing

@MainActor
struct AppLogTests {
    /// A private defaults suite per test, removed again by `forget`.
    private let suiteName = "test-\(UUID().uuidString)"

    private func makeStore() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: suiteName))
    }

    private func forget(_ store: UserDefaults) {
        store.removePersistentDomain(forName: suiteName)
    }

    private func storedEntries(in store: UserDefaults) throws -> [LogEntry] {
        let data = try #require(store.data(forKey: "debugLogs"))
        return try JSONDecoder().decode([LogEntry].self, from: data)
    }

    @Test func startsEmptyWhenNothingWasStored() throws {
        let store = try makeStore()
        defer { forget(store) }

        #expect(AppLog(defaults: store).entries.isEmpty)
    }

    @Test func loggingAddsAnEntry() async throws {
        let store = try makeStore()
        defer { forget(store) }
        let log = AppLog(defaults: store)
        let before = Date()

        log.log("could not load", level: .error, source: "AlbumsView.swift:12")

        #expect(await waitUntil { log.entries.count == 1 })
        let entry = try #require(log.entries.first)
        #expect(entry.message == "could not load")
        #expect(entry.level == .error)
        #expect(entry.source == "AlbumsView.swift:12")
        #expect(entry.date >= before)
        #expect(entry.date <= Date())
    }

    @Test func theSourceIsOptional() async throws {
        let store = try makeStore()
        defer { forget(store) }
        let log = AppLog(defaults: store)

        log.log("started", level: .info)

        #expect(await waitUntil { log.entries.count == 1 })
        #expect(log.entries.first?.source == nil)
        #expect(log.entries.first?.level == .info)
    }

    @Test func entriesAreKeptInTheOrderTheyWereLogged() async throws {
        let store = try makeStore()
        defer { forget(store) }
        let log = AppLog(defaults: store)

        for message in ["first", "second", "third"] {
            log.log(message, level: .info)
        }

        #expect(await waitUntil { log.entries.count == 3 })
        #expect(log.entries.map(\.message) == ["first", "second", "third"])
        #expect(Set(log.entries.map(\.id)).count == 3)
    }

    @Test func onlyTheNewestTwoHundredEntriesAreKept() async throws {
        let store = try makeStore()
        defer { forget(store) }
        let log = AppLog(defaults: store)

        for index in 0 ..< 205 {
            log.log("entry \(index)", level: .info)
        }

        #expect(await waitUntil { log.entries.last?.message == "entry 204" })
        #expect(log.entries.count == 200)
        #expect(log.entries.first?.message == "entry 5")
        #expect(try storedEntries(in: store).count == 200)
    }

    @Test func entriesSurviveARelaunch() async throws {
        let store = try makeStore()
        defer { forget(store) }
        let log = AppLog(defaults: store)
        log.log("before the relaunch", level: .error, source: "Somewhere.swift:1")
        #expect(await waitUntil { log.entries.count == 1 })

        let relaunched = AppLog(defaults: store)

        #expect(relaunched.entries.map(\.id) == log.entries.map(\.id))
        let entry = try #require(relaunched.entries.first)
        #expect(entry.message == "before the relaunch")
        #expect(entry.level == .error)
        #expect(entry.source == "Somewhere.swift:1")
    }

    @Test func clearRemovesTheEntriesAlsoFromTheStore() async throws {
        let store = try makeStore()
        defer { forget(store) }
        let log = AppLog(defaults: store)
        log.log("to be cleared", level: .error)
        #expect(await waitUntil { log.entries.count == 1 })

        log.clear()

        #expect(await waitUntil { log.entries.isEmpty })
        #expect(try storedEntries(in: store).isEmpty)
        #expect(AppLog(defaults: store).entries.isEmpty)
    }

    @Test func unreadableStoredLogsAreIgnored() throws {
        let store = try makeStore()
        defer { forget(store) }
        store.set(Data("not json".utf8), forKey: "debugLogs")

        #expect(AppLog(defaults: store).entries.isEmpty)
    }

    /// The level is written into the stored logs by its raw value.
    @Test func levelRawValuesAreStable() {
        #expect(LogLevel.info.rawValue == "info")
        #expect(LogLevel.error.rawValue == "error")
    }
}
