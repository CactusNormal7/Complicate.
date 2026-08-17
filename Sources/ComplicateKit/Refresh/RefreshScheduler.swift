import Foundation

/// Decides *what* to refresh and *when* to ask to be woken again.
///
/// The scheduler is pure and synchronous so it can be unit-tested without a
/// watch, a phone, or a clock: give it a snapshot and a date, get back a plan.
public struct RefreshScheduler: Sendable {

    public struct Plan: Sendable, Equatable {
        /// Metrics worth reading on this wake-up.
        public var metricsToRefresh: Set<MetricKind>
        /// When the app should ask watchOS to wake it again.
        public var nextWakeDate: Date
        /// When WidgetKit should rebuild the timeline, independent of the wake-up.
        public var nextTimelineReload: Date
        /// `true` when nothing is due and we should hand the budget back unspent.
        public var isIdle: Bool { metricsToRefresh.isEmpty }
    }

    /// Metrics currently placed on a face. Refreshing anything else is pure waste.
    public var installedMetrics: Set<MetricKind>
    public var budget: RefreshBudget

    public init(installedMetrics: Set<MetricKind>, budget: RefreshBudget = .shared) {
        self.installedMetrics = installedMetrics
        self.budget = budget
    }

    /// Builds the plan for a wake-up at `date`.
    public func plan(snapshot: MetricSnapshot, at date: Date = .now) -> Plan {
        let due = installedMetrics.filter { kind in
            snapshot.age(of: kind, now: date) >= effectiveInterval(for: kind, at: date)
        }

        // Opportunistic top-up: once we are already awake and talking to
        // HealthKit, reading a second cheap metric costs almost nothing, while a
        // second wake-up costs a whole slot of budget. So anything at 60 % of its
        // interval rides along.
        let ridealong = installedMetrics.filter { kind in
            let interval = effectiveInterval(for: kind, at: date)
            let age = snapshot.age(of: kind, now: date)
            return age >= interval * 0.6 && kind.descriptor.authorization == .health
        }

        let toRefresh = due.isEmpty ? [] : due.union(ridealong)

        return Plan(metricsToRefresh: toRefresh,
                    nextWakeDate: nextWakeDate(snapshot: snapshot, at: date),
                    nextTimelineReload: nextTimelineReload(snapshot: snapshot, at: date))
    }

    /// A metric's refresh interval, stretched when the data cannot meaningfully
    /// change. Reading step count at 3 am buys nothing; reading it at 8 am does.
    public func effectiveInterval(for kind: MetricKind, at date: Date) -> TimeInterval {
        let base = kind.descriptor.minimumRefreshInterval
        let hour = Calendar.current.component(.hour, from: date)
        let isOvernight = hour >= 0 && hour < 6

        switch kind {
        case .steps, .walkingRunningDistance, .flightsClimbed,
             .standMinutes, .exerciseMinutes, .screenTime, .notificationCount:
            // Daytime counters: flat overnight.
            return isOvernight ? base * 4 : base

        case .sleepDuration, .sleepStages, .respiratoryRate, .wristTemperature:
            // Only meaningful once the night is over; cheap to skip until morning.
            return isOvernight ? base * 3 : base

        case .heartRateZone:
            // Only fast while a workout is running; the provider narrows this
            // further by returning `.noData` outside of one.
            return base

        default:
            return base
        }
    }

    /// The next moment worth being awake for, clamped to what the budget allows.
    public func nextWakeDate(snapshot: MetricSnapshot, at date: Date) -> Date {
        let earliestDue = installedMetrics.compactMap { kind -> Date? in
            let interval = effectiveInterval(for: kind, at: date)
            let last = snapshot.lastRefresh[kind] ?? .distantPast
            let due = last.addingTimeInterval(interval)
            return due > date ? due : date.addingTimeInterval(60)
        }.min() ?? date.addingTimeInterval(30 * 60)

        let budgetFloor = budget.nextAvailableDate(.watchBackgroundRefresh, at: date)

        // Never schedule tighter than 15 minutes even when a metric claims it
        // wants more: watchOS will coalesce or drop the request, and the wasted
        // slot is taken out of the same hourly allowance.
        let hardFloor = date.addingTimeInterval(15 * 60)

        return max(earliestDue, budgetFloor, hardFloor)
    }

    /// When WidgetKit should rebuild the timeline.
    ///
    /// This is separate from the wake-up: some metrics change *predictably*
    /// without any new data (a countdown to the next event, an autonomy
    /// estimate), and those can be rendered from the existing snapshot at a
    /// future date with no refresh at all.
    public func nextTimelineReload(snapshot: MetricSnapshot, at date: Date) -> Date {
        var candidates: [Date] = [date.addingTimeInterval(30 * 60)]

        if installedMetrics.contains(.nextEvent),
           let value = snapshot[.nextEvent], let seconds = value.number, seconds > 0 {
            // Redraw a minute before the countdown would go negative, and at
            // least every 5 minutes while the event is within the hour.
            let eventDate = value.date.addingTimeInterval(seconds)
            candidates.append(eventDate)
            if seconds < 3600 { candidates.append(date.addingTimeInterval(5 * 60)) }
        }

        if installedMetrics.contains(.batteryTimeRemaining) {
            candidates.append(date.addingTimeInterval(15 * 60))
        }

        // Midnight resets every "today" counter, so always redraw there.
        if let midnight = Calendar.current.nextDate(after: date,
                                                    matching: DateComponents(hour: 0, minute: 0),
                                                    matchingPolicy: .nextTime) {
            candidates.append(midnight)
        }

        let soonest = candidates.filter { $0 > date }.min() ?? date.addingTimeInterval(30 * 60)
        // WidgetKit also meters reloads; five minutes is the practical floor.
        return max(soonest, date.addingTimeInterval(5 * 60))
    }

    /// Timeline entry dates for values that evolve on their own between refreshes.
    /// Lets one refresh produce several minutes of correct-looking countdown.
    public static func projectionDates(for kind: MetricKind,
                                       value: MetricValue,
                                       from date: Date,
                                       limit: Int = 12) -> [Date] {
        switch kind.descriptor.scale {
        case .countdown:
            guard let seconds = value.number, seconds > 0 else { return [date] }
            let step: TimeInterval = seconds < 3600 ? 60 : 300
            let count = min(limit, max(1, Int(seconds / step)))
            return (0..<count).map { date.addingTimeInterval(Double($0) * step) }
        default:
            return [date]
        }
    }
}
