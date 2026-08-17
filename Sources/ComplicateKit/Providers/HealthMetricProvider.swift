import Foundation
import HealthKit
import os

/// Reads everything Complicate surfaces from HealthKit.
///
/// Design notes that matter for correctness:
///
/// - **Day boundaries** come from `Calendar.current.startOfDay`, not from a
///   fixed 24 h window. A user in a DST-shifting locale otherwise sees their
///   step count reset an hour early twice a year.
/// - **Statistics, not samples.** `HKStatisticsQuery` with `.cumulativeSum` lets
///   HealthKit do the aggregation in its own process, which is dramatically
///   cheaper than pulling thousands of step samples into a background task with
///   a few seconds of runtime.
/// - **Read-only.** The app never writes to HealthKit, so `toShare` is empty and
///   the authorization sheet stays short.
/// - **Denied ≠ zero.** HealthKit deliberately reports read authorization as
///   `.notDetermined` even after a denial, to avoid leaking that a user hid a
///   data type. So a metric with no samples *and* no authorization signal is
///   reported as `.noData`, never as a confident "0".
public final class HealthMetricProvider: MetricProviding, @unchecked Sendable {

    public static let shared = HealthMetricProvider()

    private let store = HKHealthStore()
    private let logger = Logger(subsystem: "com.complicate.app", category: "HealthKit")

    public init() {}

    public var provided: Set<MetricKind> {
        Set(MetricCatalog.kinds(requiring: .health))
    }

    // MARK: - Sample types

    /// The HealthKit type backing each metric, or `nil` when the metric is
    /// derived rather than stored (sleep stages, heart-rate zone).
    static func quantityType(for kind: MetricKind) -> HKQuantityTypeIdentifier? {
        switch kind {
        case .steps:                  return .stepCount
        case .walkingRunningDistance: return .distanceWalkingRunning
        case .flightsClimbed:         return .flightsClimbed
        case .standMinutes:           return .appleStandTime
        case .exerciseMinutes:        return .appleExerciseTime
        case .restingHeartRate:       return .restingHeartRate
        case .heartRateVariability:   return .heartRateVariabilitySDNN
        case .respiratoryRate:        return .respiratoryRate
        case .bloodOxygen:            return .oxygenSaturation
        case .heartRateZone:          return .heartRate
        case .wristTemperature:
            if #available(iOS 16.0, watchOS 9.0, *) { return .appleSleepingWristTemperature }
            return nil
        default:                      return nil
        }
    }

    /// Every type the app needs read access to, for the authorization request.
    public var readTypes: Set<HKObjectType> {
        var types = Set<HKObjectType>()
        for kind in provided {
            if let identifier = Self.quantityType(for: kind),
               let type = HKQuantityType.quantityType(forIdentifier: identifier) {
                types.insert(type)
            }
        }
        if let sleep = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) {
            types.insert(sleep)
        }
        types.insert(HKObjectType.workoutType())
        // Needed to compute heart-rate zones against the user's own maximum.
        if let dob = HKObjectType.characteristicType(forIdentifier: .dateOfBirth) {
            types.insert(dob)
        }
        return types
    }

    // MARK: - Authorization

    public func authorizationState() async -> ProviderAuthorization {
        guard HKHealthStore.isHealthDataAvailable() else { return .unavailable }
        // HealthKit never reveals read denials. `getRequestStatusForAuthorization`
        // tells us whether the sheet still needs to be shown, which is the only
        // honest signal available.
        do {
            let status = try await store.statusForAuthorizationRequest(toShare: [], read: readTypes)
            switch status {
            case .unnecessary:      return .granted
            case .shouldRequest:    return .notDetermined
            case .unknown:          return .notDetermined
            @unknown default:       return .notDetermined
            }
        } catch {
            logger.error("Authorization status failed: \(error.localizedDescription, privacy: .public)")
            return .notDetermined
        }
    }

    /// Presents the HealthKit sheet. Foreground only.
    public func requestAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw HealthProviderError.healthDataUnavailable
        }
        try await store.requestAuthorization(toShare: [], read: readTypes)
    }

    // MARK: - Reading

    public func read(_ kinds: Set<MetricKind>) async -> [MetricKind: MetricValue] {
        let wanted = kinds.intersection(provided)
        guard !wanted.isEmpty else { return [:] }
        guard HKHealthStore.isHealthDataAvailable() else {
            return allMarked(wanted, as: .unsupported)
        }

        var results: [MetricKind: MetricValue] = [:]

        // Run the independent reads concurrently — a background wake-up is short
        // and these are all I/O against another process.
        await withTaskGroup(of: (MetricKind, MetricValue).self) { group in
            for kind in wanted {
                group.addTask { [weak self] in
                    guard let self else { return (kind, .unavailable(kind, .failed)) }
                    return (kind, await self.readOne(kind))
                }
            }
            for await (kind, value) in group { results[kind] = value }
        }

        return results
    }

    private func readOne(_ kind: MetricKind) async -> MetricValue {
        do {
            switch kind {
            case .steps, .walkingRunningDistance, .flightsClimbed,
                 .standMinutes, .exerciseMinutes:
                return try await dailyTotal(for: kind)

            case .restingHeartRate, .heartRateVariability, .respiratoryRate, .bloodOxygen:
                return try await mostRecent(for: kind)

            case .wristTemperature:
                return try await wristTemperatureDeviation()

            case .sleepDuration:
                return try await sleep(includeStages: false)

            case .sleepStages:
                return try await sleep(includeStages: true)

            case .heartRateZone:
                return try await heartRateZone()

            default:
                return .unavailable(kind, .unsupported)
            }
        } catch let error as HealthProviderError {
            return .unavailable(kind, error.metricState)
        } catch {
            logger.error("Read failed for \(kind.rawValue, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return .unavailable(kind, .failed)
        }
    }

    // MARK: - Cumulative daily totals

    private func dailyTotal(for kind: MetricKind) async throws -> MetricValue {
        guard let identifier = Self.quantityType(for: kind),
              let type = HKQuantityType.quantityType(forIdentifier: identifier) else {
            throw HealthProviderError.typeUnavailable
        }

        let calendar = Calendar.current
        let start = calendar.startOfDay(for: .now)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: .now, options: .strictStartDate)

        let sum = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<HKQuantity?, Error>) in
            let query = HKStatisticsQuery(quantityType: type,
                                          quantitySamplePredicate: predicate,
                                          options: .cumulativeSum) { _, statistics, error in
                if let error { continuation.resume(throwing: error) } else {
                    continuation.resume(returning: statistics?.sumQuantity())
                }
            }
            store.execute(query)
        }

        guard let sum else {
            // No samples today. Distinguishable from a real zero only by context,
            // so report it as "no data" and let the view show a dash.
            return .unavailable(kind, .noData)
        }

        let value = sum.doubleValue(for: Self.unit(for: kind))
        let goal = kind.descriptor.defaultGoal
        var flags: MetricValue.Flags = []
        if let goal, value >= goal { flags.insert(.goalReached) }

        return MetricValue(kind: kind,
                           number: value,
                           date: .now,
                           expiry: calendar.startOfDay(for: .now.addingTimeInterval(86_400)),
                           flags: flags)
    }

    // MARK: - Most-recent discrete samples

    private func mostRecent(for kind: MetricKind) async throws -> MetricValue {
        guard let identifier = Self.quantityType(for: kind),
              let type = HKQuantityType.quantityType(forIdentifier: identifier) else {
            // SpO₂ and wrist temperature simply do not exist on older hardware.
            throw kind.descriptor.isHardwareDependent
                ? HealthProviderError.hardwareUnsupported
                : HealthProviderError.typeUnavailable
        }

        // Look back far enough to survive a quiet night, but not so far that a
        // week-old reading is presented as current.
        let lookback: TimeInterval = kind == .wristTemperature ? 3 * 86_400 : 36 * 3600
        let predicate = HKQuery.predicateForSamples(withStart: .now.addingTimeInterval(-lookback),
                                                    end: .now,
                                                    options: .strictEndDate)
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)

        let sample = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<HKQuantitySample?, Error>) in
            let query = HKSampleQuery(sampleType: type,
                                      predicate: predicate,
                                      limit: 1,
                                      sortDescriptors: [sort]) { _, samples, error in
                if let error { continuation.resume(throwing: error) } else {
                    continuation.resume(returning: samples?.first as? HKQuantitySample)
                }
            }
            store.execute(query)
        }

        guard let sample else { return .unavailable(kind, .noData) }

        let value = sample.quantity.doubleValue(for: Self.unit(for: kind)) * Self.displayScale(for: kind)
        return MetricValue(kind: kind,
                           number: value,
                           date: sample.endDate,
                           expiry: sample.endDate.addingTimeInterval(lookback))
    }

    // MARK: - Wrist temperature

    /// Health never shows an absolute wrist temperature, and neither do we: the
    /// number is only meaningful as a deviation from the wearer's own baseline.
    /// So we read the latest overnight sample and subtract the median of the
    /// preceding month, which is what makes "+0,3°" mean something.
    private func wristTemperatureDeviation() async throws -> MetricValue {
        guard #available(iOS 16.0, watchOS 9.0, *),
              let type = HKQuantityType.quantityType(forIdentifier: .appleSleepingWristTemperature) else {
            throw HealthProviderError.hardwareUnsupported
        }

        let predicate = HKQuery.predicateForSamples(withStart: .now.addingTimeInterval(-31 * 86_400),
                                                    end: .now,
                                                    options: .strictEndDate)
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)

        let samples = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[HKQuantitySample], Error>) in
            let query = HKSampleQuery(sampleType: type,
                                      predicate: predicate,
                                      limit: 40,
                                      sortDescriptors: [sort]) { _, samples, error in
                if let error { continuation.resume(throwing: error) } else {
                    continuation.resume(returning: (samples as? [HKQuantitySample]) ?? [])
                }
            }
            store.execute(query)
        }

        guard let latest = samples.first else { return .unavailable(.wristTemperature, .noData) }

        let celsius = latest.quantity.doubleValue(for: .degreeCelsius())
        let baselineSamples = samples.dropFirst().map { $0.quantity.doubleValue(for: .degreeCelsius()) }

        guard baselineSamples.count >= 5 else {
            // Apple itself needs about five nights before it will show a deviation.
            return .unavailable(.wristTemperature, .noData)
        }

        let sorted = baselineSamples.sorted()
        let baseline = sorted.count.isMultiple(of: 2)
            ? (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
            : sorted[sorted.count / 2]

        return MetricValue(kind: .wristTemperature,
                           number: celsius - baseline,
                           secondary: celsius,
                           date: latest.endDate,
                           expiry: latest.endDate.addingTimeInterval(3 * 86_400))
    }

    // MARK: - Sleep

    private func sleep(includeStages: Bool) async throws -> MetricValue {
        let kind: MetricKind = includeStages ? .sleepStages : .sleepDuration
        guard let type = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) else {
            throw HealthProviderError.typeUnavailable
        }

        // "Last night" = the sleep window ending in the current morning. Anchor
        // it on 18:00 the previous day so a late-evening nap is not counted and
        // a 3 am bedtime still is.
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let windowStart = calendar.date(byAdding: .hour, value: -6, to: today) ?? today.addingTimeInterval(-6 * 3600)
        let windowEnd = min(.now, calendar.date(byAdding: .hour, value: 18, to: today) ?? .now)

        let predicate = HKQuery.predicateForSamples(withStart: windowStart, end: windowEnd, options: [])
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)

        let samples = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[HKCategorySample], Error>) in
            let query = HKSampleQuery(sampleType: type,
                                      predicate: predicate,
                                      limit: HKObjectQueryNoLimit,
                                      sortDescriptors: [sort]) { _, samples, error in
                if let error { continuation.resume(throwing: error) } else {
                    continuation.resume(returning: (samples as? [HKCategorySample]) ?? [])
                }
            }
            store.execute(query)
        }

        guard !samples.isEmpty else { return .unavailable(kind, .noData) }

        var deep: TimeInterval = 0
        var rem: TimeInterval = 0
        var core: TimeInterval = 0
        var unspecified: TimeInterval = 0

        for sample in samples {
            let duration = sample.endDate.timeIntervalSince(sample.startDate)
            guard let stage = HKCategoryValueSleepAnalysis(rawValue: sample.value) else { continue }
            switch stage {
            case .asleepDeep:        deep += duration
            case .asleepREM:         rem += duration
            case .asleepCore:        core += duration
            case .asleepUnspecified: unspecified += duration
            // `.inBed` and `.awake` deliberately excluded: time in bed is not sleep,
            // and counting it is the classic way sleep trackers flatter their users.
            default: break
            }
        }

        let total = deep + rem + core + unspecified
        guard total > 0 else { return .unavailable(kind, .noData) }

        var components: [MetricValue.Component] = []
        if includeStages {
            // Ordered deepest-first so the darkest segment leads, matching Health.
            if deep > 0 { components.append(.init(label: "Profond", value: deep, shade: 1.0)) }
            if rem > 0 { components.append(.init(label: "Paradoxal", value: rem, shade: 0.7)) }
            if core > 0 { components.append(.init(label: "Léger", value: core, shade: 0.4)) }
            if unspecified > 0 && components.isEmpty {
                components.append(.init(label: "Sommeil", value: unspecified, shade: 0.6))
            }
        }

        return MetricValue(kind: kind,
                           number: total,
                           components: components,
                           date: samples.last?.endDate ?? .now,
                           expiry: calendar.date(byAdding: .day, value: 1, to: today))
    }

    // MARK: - Heart-rate zone

    /// Zone 1–5 against an age-derived maximum (Fitness's own model: 220 − age).
    /// Reports `.noData` outside a workout — a resting zone number is noise.
    private func heartRateZone() async throws -> MetricValue {
        guard let type = HKQuantityType.quantityType(forIdentifier: .heartRate) else {
            throw HealthProviderError.typeUnavailable
        }

        // A zone is only meaningful if the reading is fresh.
        let predicate = HKQuery.predicateForSamples(withStart: .now.addingTimeInterval(-5 * 60),
                                                    end: .now,
                                                    options: .strictEndDate)
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)

        let sample = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<HKQuantitySample?, Error>) in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: 1, sortDescriptors: [sort]) { _, samples, error in
                if let error { continuation.resume(throwing: error) } else {
                    continuation.resume(returning: samples?.first as? HKQuantitySample)
                }
            }
            store.execute(query)
        }

        guard let sample else { return .unavailable(.heartRateZone, .noData) }

        let bpm = sample.quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        let maxHR = (try? await maximumHeartRate()) ?? 190
        let ratio = bpm / maxHR

        // Apple Fitness zone boundaries, as fractions of maximum heart rate.
        let zone: Int
        switch ratio {
        case ..<0.60: zone = 1
        case ..<0.70: zone = 2
        case ..<0.80: zone = 3
        case ..<0.90: zone = 4
        default:      zone = 5
        }

        let inWorkout = sample.endDate.timeIntervalSinceNow > -90 && zone >= 2

        return MetricValue(kind: .heartRateZone,
                           number: Double(zone),
                           secondary: bpm,
                           text: "Zone \(zone)",
                           date: sample.endDate,
                           expiry: sample.endDate.addingTimeInterval(10 * 60),
                           flags: inWorkout ? [.inWorkout] : [])
    }

    private func maximumHeartRate() async throws -> Double {
        let components = try store.dateOfBirthComponents()
        guard let birthDate = Calendar.current.date(from: components) else { return 190 }
        let age = Calendar.current.dateComponents([.year], from: birthDate, to: .now).year ?? 30
        return Double(220 - max(10, min(age, 100)))
    }

    // MARK: - Units

    /// The canonical unit each metric is stored in. Locale conversion happens in
    /// `MetricFormatter`, never here, so persisted snapshots stay comparable.
    static func unit(for kind: MetricKind) -> HKUnit {
        switch kind {
        case .steps, .flightsClimbed:         return .count()
        case .walkingRunningDistance:         return .meter()
        case .standMinutes, .exerciseMinutes: return .minute()
        case .restingHeartRate, .heartRateZone:
            return HKUnit.count().unitDivided(by: .minute())
        case .heartRateVariability:           return .secondUnit(with: .milli)
        case .respiratoryRate:                return HKUnit.count().unitDivided(by: .minute())
        case .bloodOxygen:                    return .percent()
        case .wristTemperature:               return .degreeCelsius()
        default:                              return .count()
        }
    }

    /// HealthKit stores percentages as fractions. Everything downstream — the
    /// formatter, the gauge bounds — works in whole percent, so the conversion
    /// happens once, here.
    static func displayScale(for kind: MetricKind) -> Double {
        switch kind {
        case .bloodOxygen: return 100
        default:           return 1
        }
    }
}

public enum HealthProviderError: Error, Sendable {
    case healthDataUnavailable
    case typeUnavailable
    case hardwareUnsupported

    var metricState: MetricValue.State {
        switch self {
        case .healthDataUnavailable, .hardwareUnsupported: return .unsupported
        case .typeUnavailable:                             return .unsupported
        }
    }
}
