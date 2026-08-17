import AppIntents
import Foundation

/// The configuration surface exposed in the watch-face editor and in the widget
/// gallery.
///
/// Four choices, deliberately: metric, style, tint, and an optional companion.
/// That is enough to make a complication feel like the user's own without
/// turning it into a design tool — which is the line the brief draws, and the
/// line that keeps every possible combination looking like it belongs on an
/// Apple Watch face.
///
/// The goal is edited in the iPhone app rather than here: it is a number, and
/// numeric entry in the face editor on a 41 mm screen is a bad experience.
@available(iOS 17.0, watchOS 10.0, *)
public struct ComplicationConfigurationIntent: WidgetConfigurationIntent {

    public static var title: LocalizedStringResource = "Complication"
    public static var description = IntentDescription("Choisissez la donnée à afficher et son style.")

    @Parameter(title: "Donnée", default: .steps)
    public var metric: MetricEntity

    @Parameter(title: "Style", default: .gaugeWithValue)
    public var style: DisplayStyleEntity

    @Parameter(title: "Couleur", default: .faceAccent)
    public var tint: TintStyleEntity

    @Parameter(title: "Donnée secondaire",
               description: "Affichée uniquement par la complication rectangulaire.")
    public var secondaryMetric: MetricEntity?

    @Parameter(title: "Afficher le libellé", default: true)
    public var showsLabel: Bool

    @Parameter(title: "Fond", default: true)
    public var showsBackground: Bool

    public init() {}

    public static var parameterSummary: some ParameterSummary {
        Summary("Afficher \(\.$metric) en \(\.$style)") {
            \.$tint
            \.$secondaryMetric
            \.$showsLabel
            \.$showsBackground
        }
    }

    /// Bridges the intent back into the domain model the views understand.
    public var configuration: ComplicationConfiguration {
        let kind = metric.kind
        return ComplicationConfiguration(
            metric: kind,
            secondaryMetric: secondaryMetric?.kind,
            style: style.style,
            tint: tint.tintStyle,
            options: ComplicationOptions(showsBackground: showsBackground,
                                         showsLabel: showsLabel,
                                         showsUnit: false),
            goalOverride: SharedStore.shared.goalOverride(for: kind)
        )
    }
}

// MARK: - Entities
//
// `AppEnum` would be the obvious fit, but it forces every case to be known at
// compile time in one flat list. An `AppEntity` with a query lets the picker be
// grouped by category and — more importantly — lets it *hide* metrics this
// device cannot produce, so a user on a Series 6 is never offered wrist
// temperature only to get a dash.

@available(iOS 17.0, watchOS 10.0, *)
public struct MetricEntity: AppEntity, Identifiable, Sendable {

    public var id: String
    public var kind: MetricKind { MetricKind(rawValue: id) ?? .steps }

    public init(_ kind: MetricKind) { self.id = kind.rawValue }

    public static var typeDisplayRepresentation: TypeDisplayRepresentation = "Donnée"
    public static var defaultQuery = MetricEntityQuery()

    public var displayRepresentation: DisplayRepresentation {
        let descriptor = kind.descriptor
        return DisplayRepresentation(
            title: LocalizedStringResource(stringLiteral: descriptor.title),
            subtitle: LocalizedStringResource(stringLiteral: descriptor.category.title),
            image: .init(systemName: descriptor.symbolName)
        )
    }

    public static let steps = MetricEntity(.steps)
}

@available(iOS 17.0, watchOS 10.0, *)
public struct MetricEntityQuery: EntityQuery, EntityStringQuery {

    public init() {}

    public func entities(for identifiers: [String]) async throws -> [MetricEntity] {
        identifiers.compactMap { MetricKind(rawValue: $0).map(MetricEntity.init) }
    }

    public func suggestedEntities() async throws -> [MetricEntity] {
        // Ordered by category so the picker reads like the iPhone app's list
        // rather than like the declaration order of an enum.
        MetricCategory.allCases
            .flatMap { MetricCatalog.kinds(in: $0) }
            .map(MetricEntity.init)
    }

    public func entities(matching string: String) async throws -> [MetricEntity] {
        let needle = string.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        return MetricKind.allCases
            .filter { kind in
                let haystack = (kind.descriptor.title + " " + kind.descriptor.shortTitle)
                    .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                return haystack.contains(needle)
            }
            .map(MetricEntity.init)
    }

    public func defaultResult() async -> MetricEntity? { .steps }
}

@available(iOS 17.0, watchOS 10.0, *)
public enum DisplayStyleEntity: String, AppEnum, Sendable {
    case value
    case valueWithLabel
    case gauge
    case gaugeWithValue
    case symbolWithValue
    case symbol

    public var style: DisplayStyle { DisplayStyle(rawValue: rawValue) ?? .gaugeWithValue }

    public static var typeDisplayRepresentation: TypeDisplayRepresentation = "Style"

    public static var caseDisplayRepresentations: [DisplayStyleEntity: DisplayRepresentation] = [
        .value:           DisplayRepresentation(title: "Chiffre seul",     image: .init(systemName: "textformat.123")),
        .valueWithLabel:  DisplayRepresentation(title: "Chiffre + label",  image: .init(systemName: "text.below.photo")),
        .gauge:           DisplayRepresentation(title: "Jauge",            image: .init(systemName: "circle.dashed")),
        .gaugeWithValue:  DisplayRepresentation(title: "Jauge + chiffre",  image: .init(systemName: "gauge.with.needle")),
        .symbolWithValue: DisplayRepresentation(title: "Icône + chiffre",  image: .init(systemName: "square.stack")),
        .symbol:          DisplayRepresentation(title: "Icône seule",      image: .init(systemName: "app"))
    ]
}

@available(iOS 17.0, watchOS 10.0, *)
public enum TintStyleEntity: String, AppEnum, Sendable {
    case faceAccent
    case metricColor
    case monochrome

    public var tintStyle: TintStyle { TintStyle(rawValue: rawValue) ?? .faceAccent }

    public static var typeDisplayRepresentation: TypeDisplayRepresentation = "Couleur"

    public static var caseDisplayRepresentations: [TintStyleEntity: DisplayRepresentation] = [
        .faceAccent:   DisplayRepresentation(title: "Couleur du cadran",
                                             subtitle: "Suit la teinte choisie pour le cadran"),
        .metricColor:  DisplayRepresentation(title: "Couleur de la donnée",
                                             subtitle: "Uniquement sur les cadrans en couleur"),
        .monochrome:   DisplayRepresentation(title: "Monochrome")
    ]
}

// MARK: - Goal storage

extension SharedStore {
    /// Per-metric goal overrides, edited on the iPhone and read here so the
    /// face editor never has to present a numeric field.
    public func goalOverride(for kind: MetricKind) -> Double? {
        let overrides = codable([String: Double].self, forKey: .goalOverrides) ?? [:]
        return overrides[kind.rawValue]
    }

    public func setGoalOverride(_ goal: Double?, for kind: MetricKind) {
        var overrides = codable([String: Double].self, forKey: .goalOverrides) ?? [:]
        overrides[kind.rawValue] = goal
        setCodable(overrides, forKey: .goalOverrides)
    }
}
