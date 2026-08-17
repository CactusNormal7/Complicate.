import Foundation
import os

/// Guards the watchOS refresh budget.
///
/// watchOS does not publish exact numbers and they change between releases, but
/// the shape of the limit is stable and well documented in behaviour:
///
/// - An app whose complication is on the *active* face gets on the order of a
///   handful of background refreshes per hour; an app that is merely installed
///   gets far fewer.
/// - `transferCurrentComplicationUserInfo(_:)` is capped at 50 high-priority
///   transfers per day from the iPhone side.
/// - Overspending does not fail loudly. The system simply stops waking you, and
///   the complication silently goes stale — which is the worst possible failure
///   mode because it looks like a bug in our code.
///
/// So Complicate spends deliberately: it keeps a rolling ledger, refuses work it
/// cannot afford, and always prefers one refresh that updates many metrics over
/// many refreshes that each update one.
public final class RefreshBudget: @unchecked Sendable {

    public struct Allowance: Sendable {
        public var perHour: Int
        public var perDay: Int

        /// Watch-side background app refresh. Conservative on purpose: budget
        /// spent early in the day is not available at 6 pm when the user is
        /// actually looking at their wrist.
        public static let watchBackgroundRefresh = Allowance(perHour: 4, perDay: 50)

        /// iPhone → Watch high-priority complication transfers.
        public static let complicationTransfer = Allowance(perHour: 6, perDay: 45)
    }

    public struct Ledger: Codable, Sendable {
        var events: [String: [Date]] = [:]
    }

    public static let shared = RefreshBudget()

    private let store: SharedStore
    private let logger = Logger(subsystem: "com.complicate.app", category: "RefreshBudget")
    private let lock = NSLock()

    public init(store: SharedStore = .shared) {
        self.store = store
    }

    /// Whether one more event of this kind can be spent right now.
    public func canSpend(_ channel: Channel, at date: Date = .now) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let recent = prunedEvents(for: channel, at: date)
        let lastHour = recent.filter { date.timeIntervalSince($0) < 3600 }.count
        return lastHour < channel.allowance.perHour && recent.count < channel.allowance.perDay
    }

    /// Records a spend. Call this *after* the work is actually handed to the system.
    public func spend(_ channel: Channel, at date: Date = .now) {
        lock.lock(); defer { lock.unlock() }
        var ledger = store.codable(Ledger.self, forKey: .reloadLedger) ?? Ledger()
        var events = (ledger.events[channel.rawValue] ?? []).filter { date.timeIntervalSince($0) < 86_400 }
        events.append(date)
        ledger.events[channel.rawValue] = events
        store.setCodable(ledger, forKey: .reloadLedger)
    }

    /// Remaining spends in the current rolling day.
    public func remaining(_ channel: Channel, at date: Date = .now) -> Int {
        lock.lock(); defer { lock.unlock() }
        return max(0, channel.allowance.perDay - prunedEvents(for: channel, at: date).count)
    }

    /// The earliest instant at which `canSpend` would return `true` again.
    public func nextAvailableDate(_ channel: Channel, at date: Date = .now) -> Date {
        lock.lock(); defer { lock.unlock() }
        let recent = prunedEvents(for: channel, at: date)
        let lastHour = recent.filter { date.timeIntervalSince($0) < 3600 }.sorted()
        guard lastHour.count >= channel.allowance.perHour,
              let oldestInWindow = lastHour.first else { return date }
        return oldestInWindow.addingTimeInterval(3600)
    }

    private func prunedEvents(for channel: Channel, at date: Date) -> [Date] {
        let ledger = store.codable(Ledger.self, forKey: .reloadLedger) ?? Ledger()
        return (ledger.events[channel.rawValue] ?? []).filter { date.timeIntervalSince($0) < 86_400 }
    }

    public enum Channel: String, Sendable, CaseIterable {
        case watchBackgroundRefresh
        case complicationTransfer

        var allowance: Allowance {
            switch self {
            case .watchBackgroundRefresh: return .watchBackgroundRefresh
            case .complicationTransfer:   return .complicationTransfer
            }
        }
    }
}
