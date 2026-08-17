import Foundation
import EventKit
import os

/// Reminders left today and the countdown to the next calendar event.
///
/// Uses the iOS 17 split authorizations: `requestFullAccessToEvents` /
/// `requestFullAccessToReminders`. Write-only calendar access is not enough for
/// us — we need to *read* the next event — so the app asks for full access and
/// explains why in the usage strings.
public final class ProductivityMetricProvider: MetricProviding, @unchecked Sendable {

    public static let shared = ProductivityMetricProvider()

    private let eventStore = EKEventStore()
    private let logger = Logger(subsystem: "com.complicate.app", category: "Productivity")

    public init() {}

    public var provided: Set<MetricKind> { [.remindersRemaining, .nextEvent] }

    public func authorizationState() async -> ProviderAuthorization {
        // The optimistic answer for "is EventKit usable at all". Callers that
        // care about one gate specifically must use the overload below — iOS 17
        // grants Calendrier and Rappels independently, and collapsing them here
        // would show "Autorisé" for a permission the user actually refused.
        let events = Self.state(for: EKEventStore.authorizationStatus(for: .event))
        let reminders = Self.state(for: EKEventStore.authorizationStatus(for: .reminder))
        if events == .granted || reminders == .granted { return .granted }
        if events == .denied && reminders == .denied { return .denied }
        return .notDetermined
    }

    public func authorizationState(for gate: MetricAuthorization) async -> ProviderAuthorization {
        switch gate {
        case .calendar:  return Self.state(for: EKEventStore.authorizationStatus(for: .event))
        case .reminders: return Self.state(for: EKEventStore.authorizationStatus(for: .reminder))
        default:         return await authorizationState()
        }
    }

    private static func state(for status: EKAuthorizationStatus) -> ProviderAuthorization {
        switch status {
        case .fullAccess:     return .granted
        case .writeOnly:      return .denied      // insufficient for reading events
        case .denied,
             .restricted:     return .denied
        case .notDetermined:  return .notDetermined
        @unknown default:     return .notDetermined
        }
    }

    public func requestCalendarAccess() async throws -> Bool {
        try await eventStore.requestFullAccessToEvents()
    }

    public func requestRemindersAccess() async throws -> Bool {
        try await eventStore.requestFullAccessToReminders()
    }

    public func read(_ kinds: Set<MetricKind>) async -> [MetricKind: MetricValue] {
        var results: [MetricKind: MetricValue] = [:]

        if kinds.contains(.nextEvent) {
            results[.nextEvent] = nextEvent()
        }
        if kinds.contains(.remindersRemaining) {
            results[.remindersRemaining] = await remindersRemaining()
        }
        return results
    }

    // MARK: - Calendar

    private func nextEvent() -> MetricValue {
        guard Self.state(for: EKEventStore.authorizationStatus(for: .event)) == .granted else {
            return .unavailable(.nextEvent, .needsPermission)
        }

        // Look 36 h ahead so "tomorrow 9 am" is still answerable at 11 pm.
        let now = Date.now
        let predicate = eventStore.predicateForEvents(withStart: now,
                                                      end: now.addingTimeInterval(36 * 3600),
                                                      calendars: nil)

        let upcoming = eventStore.events(matching: predicate)
            .filter { event in
                // All-day events have no meaningful countdown, and a declined
                // invitation is not something to put on a watch face.
                !event.isAllDay
                    && event.startDate > now
                    && event.status != .canceled
                    && !isDeclined(event)
            }
            .sorted { $0.startDate < $1.startDate }

        guard let event = upcoming.first else {
            return .unavailable(.nextEvent, .noData)
        }

        let seconds = event.startDate.timeIntervalSince(now)
        return MetricValue(kind: .nextEvent,
                           number: seconds,
                           text: event.title,
                           date: now,
                           expiry: event.startDate.addingTimeInterval(60))
    }

    private func isDeclined(_ event: EKEvent) -> Bool {
        guard let attendees = event.attendees else { return false }
        return attendees.contains { $0.isCurrentUser && $0.participantStatus == .declined }
    }

    // MARK: - Reminders

    private func remindersRemaining() async -> MetricValue {
        guard Self.state(for: EKEventStore.authorizationStatus(for: .reminder)) == .granted else {
            return .unavailable(.remindersRemaining, .needsPermission)
        }

        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: .now)
        guard let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) else {
            return .unavailable(.remindersRemaining, .failed)
        }

        let predicate = eventStore.predicateForIncompleteReminders(withDueDateStarting: nil,
                                                                   ending: endOfDay,
                                                                   calendars: nil)

        let reminders: [EKReminder] = await withCheckedContinuation { continuation in
            eventStore.fetchReminders(matching: predicate) { reminders in
                continuation.resume(returning: reminders ?? [])
            }
        }

        // Overdue items count too — they are precisely what "restant" means to a
        // user glancing at their wrist — but they are surfaced separately so the
        // rectangular family can call them out.
        let overdue = reminders.filter { reminder in
            guard let due = reminder.dueDateComponents?.date else { return false }
            return due < startOfDay
        }.count

        return MetricValue(kind: .remindersRemaining,
                           number: Double(reminders.count),
                           secondary: overdue > 0 ? Double(overdue) : nil,
                           date: .now,
                           expiry: endOfDay)
    }
}
