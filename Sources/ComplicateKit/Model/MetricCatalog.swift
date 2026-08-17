import Foundation

/// The single source of truth for metric metadata.
///
/// Everything downstream — the picker, the tint palette, the refresh scheduler,
/// the WatchConnectivity router — reads from here, so adding a metric means
/// adding one row below plus a provider that answers for it.
public enum MetricCatalog {

    public static let all: [MetricDescriptor] = MetricKind.allCases.map(descriptor(for:))

    public static func descriptor(for kind: MetricKind) -> MetricDescriptor {
        switch kind {

        // MARK: - Activité physique

        case .steps:
            return .init(kind: kind,
                         title: "Pas",
                         shortTitle: "PAS",
                         symbolName: "figure.walk",
                         category: .activity,
                         origin: .shared,
                         authorization: .health,
                         scale: .goal(default: 10_000, unit: "pas"),
                         minimumRefreshInterval: 15 * 60,
                         isHardwareDependent: false)

        case .walkingRunningDistance:
            return .init(kind: kind,
                         title: "Distance",
                         shortTitle: "DIST",
                         symbolName: "figure.run",
                         category: .activity,
                         origin: .shared,
                         authorization: .health,
                         scale: .goal(default: 5_000, unit: "m"),
                         minimumRefreshInterval: 15 * 60,
                         isHardwareDependent: false)

        case .flightsClimbed:
            return .init(kind: kind,
                         title: "Étages montés",
                         shortTitle: "ÉTAGES",
                         symbolName: "figure.stairs",
                         category: .activity,
                         origin: .shared,
                         authorization: .health,
                         scale: .goal(default: 10, unit: "étages"),
                         minimumRefreshInterval: 20 * 60,
                         isHardwareDependent: false)

        case .standMinutes:
            return .init(kind: kind,
                         title: "Minutes debout",
                         shortTitle: "DEBOUT",
                         symbolName: "figure.stand",
                         category: .activity,
                         origin: .shared,
                         authorization: .health,
                         scale: .goal(default: 12 * 60, unit: "min"),
                         minimumRefreshInterval: 20 * 60,
                         isHardwareDependent: false)

        case .exerciseMinutes:
            return .init(kind: kind,
                         title: "Minutes d'exercice",
                         shortTitle: "EXO",
                         symbolName: "figure.highintensity.intervaltraining",
                         category: .activity,
                         origin: .shared,
                         authorization: .health,
                         scale: .goal(default: 30, unit: "min"),
                         minimumRefreshInterval: 15 * 60,
                         isHardwareDependent: false)

        // MARK: - Cœur

        case .restingHeartRate:
            return .init(kind: kind,
                         title: "FC au repos",
                         shortTitle: "REPOS",
                         symbolName: "heart",
                         category: .heart,
                         origin: .shared,
                         authorization: .health,
                         scale: .bounded(lower: 35, upper: 110),
                         minimumRefreshInterval: 60 * 60,
                         isHardwareDependent: false)

        case .heartRateVariability:
            return .init(kind: kind,
                         title: "Variabilité (VFC)",
                         shortTitle: "VFC",
                         symbolName: "waveform.path.ecg",
                         category: .heart,
                         origin: .shared,
                         authorization: .health,
                         scale: .bounded(lower: 10, upper: 150),
                         minimumRefreshInterval: 60 * 60,
                         isHardwareDependent: false)

        case .heartRateZone:
            return .init(kind: kind,
                         title: "Zone cardio",
                         shortTitle: "ZONE",
                         symbolName: "heart.circle",
                         category: .heart,
                         origin: .shared,
                         authorization: .health,
                         scale: .bounded(lower: 0, upper: 5),
                         minimumRefreshInterval: 5 * 60,
                         isHardwareDependent: false)

        // MARK: - Sommeil & respiration

        case .sleepDuration:
            return .init(kind: kind,
                         title: "Sommeil",
                         shortTitle: "SOMMEIL",
                         symbolName: "bed.double",
                         category: .sleep,
                         origin: .shared,
                         authorization: .health,
                         scale: .goal(default: 8 * 3600, unit: "h"),
                         minimumRefreshInterval: 3 * 60 * 60,
                         isHardwareDependent: false)

        case .sleepStages:
            return .init(kind: kind,
                         title: "Phases de sommeil",
                         shortTitle: "PHASES",
                         symbolName: "chart.bar.fill",
                         category: .sleep,
                         origin: .shared,
                         authorization: .health,
                         scale: .goal(default: 8 * 3600, unit: "h"),
                         minimumRefreshInterval: 3 * 60 * 60,
                         isHardwareDependent: false)

        case .respiratoryRate:
            return .init(kind: kind,
                         title: "Fréquence respiratoire",
                         shortTitle: "RESP",
                         symbolName: "lungs",
                         category: .respiratory,
                         origin: .shared,
                         authorization: .health,
                         scale: .bounded(lower: 8, upper: 25),
                         minimumRefreshInterval: 3 * 60 * 60,
                         isHardwareDependent: false)

        case .bloodOxygen:
            return .init(kind: kind,
                         title: "Oxygène sanguin",
                         shortTitle: "SpO₂",
                         symbolName: "drop.degreesign",
                         category: .respiratory,
                         origin: .shared,
                         authorization: .health,
                         scale: .bounded(lower: 70, upper: 100),
                         minimumRefreshInterval: 60 * 60,
                         isHardwareDependent: true)

        case .wristTemperature:
            return .init(kind: kind,
                         title: "Température du poignet",
                         shortTitle: "TEMP",
                         symbolName: "thermometer.medium",
                         category: .sleep,
                         origin: .shared,
                         authorization: .health,
                         scale: .bounded(lower: -2, upper: 2),
                         minimumRefreshInterval: 6 * 60 * 60,
                         isHardwareDependent: true)

        // MARK: - Usage iPhone

        case .screenTime:
            return .init(kind: kind,
                         title: "Temps d'écran",
                         shortTitle: "ÉCRAN",
                         symbolName: "hourglass",
                         category: .usage,
                         origin: .phoneOnly,
                         authorization: .screenTime,
                         scale: .goal(default: 3 * 3600, unit: "h"),
                         minimumRefreshInterval: 30 * 60,
                         isHardwareDependent: false)

        case .notificationCount:
            return .init(kind: kind,
                         title: "Notifications reçues",
                         shortTitle: "NOTIFS",
                         symbolName: "bell.badge",
                         category: .usage,
                         origin: .phoneOnly,
                         authorization: .screenTime,
                         scale: .goal(default: 100, unit: "notifs"),
                         minimumRefreshInterval: 30 * 60,
                         isHardwareDependent: false)

        case .topApplication:
            return .init(kind: kind,
                         title: "App la plus utilisée",
                         shortTitle: "TOP APP",
                         symbolName: "app.badge.checkmark",
                         category: .usage,
                         origin: .phoneOnly,
                         authorization: .screenTime,
                         scale: .unbounded,
                         minimumRefreshInterval: 60 * 60,
                         isHardwareDependent: false)

        // MARK: - Batterie

        case .combinedBattery:
            return .init(kind: kind,
                         title: "Batteries iPhone + Watch",
                         shortTitle: "BATT",
                         symbolName: "battery.100percent",
                         category: .power,
                         origin: .shared,
                         authorization: .none,
                         scale: .bounded(lower: 0, upper: 100),
                         minimumRefreshInterval: 10 * 60,
                         isHardwareDependent: false)

        case .batteryTimeRemaining:
            return .init(kind: kind,
                         title: "Autonomie estimée",
                         shortTitle: "AUTO",
                         symbolName: "battery.75percent.bolt",
                         category: .power,
                         origin: .shared,
                         authorization: .none,
                         scale: .countdown(horizon: 24 * 3600),
                         minimumRefreshInterval: 15 * 60,
                         isHardwareDependent: false)

        // MARK: - Stockage & système

        case .deviceStorage:
            return .init(kind: kind,
                         title: "Stockage iPhone",
                         shortTitle: "STOCK",
                         symbolName: "internaldrive",
                         category: .system,
                         origin: .phoneOnly,
                         authorization: .none,
                         scale: .bounded(lower: 0, upper: 100),
                         minimumRefreshInterval: 4 * 60 * 60,
                         isHardwareDependent: false)

        case .systemVersion:
            return .init(kind: kind,
                         title: "Version du système",
                         shortTitle: "OS",
                         symbolName: "gear.badge",
                         category: .system,
                         origin: .shared,
                         authorization: .none,
                         scale: .unbounded,
                         minimumRefreshInterval: 12 * 60 * 60,
                         isHardwareDependent: false)

        // MARK: - Calendrier & productivité

        case .remindersRemaining:
            return .init(kind: kind,
                         title: "Rappels restants",
                         shortTitle: "RAPPELS",
                         symbolName: "checklist",
                         category: .productivity,
                         origin: .shared,
                         authorization: .reminders,
                         scale: .unbounded,
                         minimumRefreshInterval: 20 * 60,
                         isHardwareDependent: false)

        case .nextEvent:
            return .init(kind: kind,
                         title: "Prochain événement",
                         shortTitle: "AGENDA",
                         symbolName: "calendar",
                         category: .productivity,
                         origin: .shared,
                         authorization: .calendar,
                         scale: .countdown(horizon: 4 * 3600),
                         minimumRefreshInterval: 15 * 60,
                         isHardwareDependent: false)

        // MARK: - Environnement

        case .airQuality:
            return .init(kind: kind,
                         title: "Qualité de l'air",
                         shortTitle: "AQI",
                         symbolName: "aqi.medium",
                         category: .environment,
                         origin: .shared,
                         authorization: .location,
                         scale: .bounded(lower: 0, upper: 300),
                         minimumRefreshInterval: 60 * 60,
                         isHardwareDependent: false)

        case .ultravioletIndex:
            return .init(kind: kind,
                         title: "Indice UV",
                         shortTitle: "UV",
                         symbolName: "sun.max.trianglebadge.exclamationmark",
                         category: .environment,
                         origin: .shared,
                         authorization: .location,
                         scale: .bounded(lower: 0, upper: 11),
                         minimumRefreshInterval: 60 * 60,
                         isHardwareDependent: false)
        }
    }

    public static func kinds(in category: MetricCategory) -> [MetricKind] {
        MetricKind.allCases.filter { $0.descriptor.category == category }
    }

    /// Metrics the iPhone must produce and push to the watch.
    public static var phoneOwned: Set<MetricKind> {
        Set(MetricKind.allCases.filter { $0.descriptor.origin == .phoneOnly })
    }

    public static func kinds(requiring authorization: MetricAuthorization) -> [MetricKind] {
        MetricKind.allCases.filter { $0.descriptor.authorization == authorization }
    }
}

extension MetricCategory {
    public var title: String {
        switch self {
        case .activity:     return "Activité"
        case .heart:        return "Cœur"
        case .sleep:        return "Sommeil"
        case .respiratory:  return "Respiration"
        case .usage:        return "Usage iPhone"
        case .power:        return "Batterie"
        case .system:       return "Système"
        case .productivity: return "Productivité"
        case .environment:  return "Environnement"
        }
    }

    public var symbolName: String {
        switch self {
        case .activity:     return "figure.walk"
        case .heart:        return "heart"
        case .sleep:        return "bed.double"
        case .respiratory:  return "lungs"
        case .usage:        return "iphone"
        case .power:        return "battery.100percent"
        case .system:       return "gear"
        case .productivity: return "checklist"
        case .environment:  return "leaf"
        }
    }
}
