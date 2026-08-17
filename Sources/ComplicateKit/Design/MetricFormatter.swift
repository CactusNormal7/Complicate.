import Foundation

/// Turns a `MetricValue` into the exact strings a complication family can afford.
///
/// Three widths, matching the three amounts of room WidgetKit ever gives us:
///
/// - `.compact`  — `.accessoryCircular` centre, `.accessoryCorner` text. Must fit
///                 roughly 4 glyphs at `.title3`, so 8 432 becomes "8,4 k".
/// - `.standard` — `.accessoryRectangular` value line, `.accessoryInline`.
/// - `.expanded` — the iPhone designer and rectangular detail lines, where the
///                 real number is worth more than the space it saves.
public enum MetricFormatter {

    public enum Width: Sendable { case compact, standard, expanded }

    // MARK: - Public API

    /// The headline string: the number, or the text for non-numeric metrics.
    public static func value(_ value: MetricValue, width: Width = .standard) -> String {
        guard value.state == .ok else { return placeholderGlyph(for: value.state, width: width) }
        if let text = value.text, value.number == nil { return text }
        guard let number = value.number else { return placeholderGlyph(for: .noData, width: width) }

        switch value.kind {
        case .steps, .flightsClimbed, .notificationCount, .remindersRemaining:
            return count(number, width: width)

        case .walkingRunningDistance:
            return distance(number, width: width)

        case .standMinutes, .exerciseMinutes:
            return minutes(number, width: width)

        case .restingHeartRate, .heartRateVariability:
            return integer(number)

        case .heartRateZone:
            return width == .compact ? "Z\(integer(number))" : "Zone \(integer(number))"

        case .sleepDuration, .sleepStages, .screenTime, .batteryTimeRemaining, .topApplication:
            return duration(number, width: width)

        case .respiratoryRate:
            return decimal(number, fractionDigits: width == .compact ? 0 : 1)

        case .bloodOxygen, .combinedBattery, .deviceStorage:
            return "\(integer(number)) %"

        case .wristTemperature:
            return signedDecimal(number, fractionDigits: 1) + "°"

        case .systemVersion:
            return value.text ?? "—"

        case .nextEvent:
            return relativeMinutes(number, width: width)

        case .airQuality:
            return integer(number)

        case .ultravioletIndex:
            return integer(number)
        }
    }

    /// The label under or beside the value. Empty when the metric speaks for itself.
    public static func label(_ value: MetricValue, width: Width = .standard) -> String {
        let descriptor = value.kind.descriptor
        switch width {
        case .compact:  return descriptor.shortTitle
        case .standard, .expanded: return descriptor.title
        }
    }

    /// A short unit suffix, or `nil` when the value string already carries it.
    public static func unit(_ value: MetricValue) -> String? {
        switch value.kind {
        case .steps:                  return "pas"
        case .flightsClimbed:         return "étages"
        case .walkingRunningDistance: return nil   // baked into the value
        case .standMinutes, .exerciseMinutes: return nil
        case .restingHeartRate:       return "bpm"
        case .heartRateVariability:   return "ms"
        case .respiratoryRate:        return "resp/min"
        case .notificationCount:      return "notifs"
        case .remindersRemaining:     return "rappels"
        case .airQuality:             return "AQI"
        case .ultravioletIndex:       return "UV"
        default:                      return nil
        }
    }

    /// The single-line string used by `.accessoryInline`, which gets one symbol
    /// plus one run of text and nothing else.
    public static func inline(_ value: MetricValue, options: ComplicationOptions) -> String {
        guard value.state == .ok else {
            return "\(value.kind.descriptor.shortTitle.capitalized) —"
        }

        let headline = self.value(value, width: .standard)
        let suffix = options.showsUnit ? unit(value).map { " \($0)" } ?? "" : ""

        switch value.kind {
        case .nextEvent:
            if let title = value.text { return "\(title) · \(headline)" }
            return headline
        case .combinedBattery:
            if let watch = value.secondary {
                return "iPhone \(integer(value.number ?? 0)) % · Watch \(integer(watch)) %"
            }
            return headline
        case .topApplication:
            if let name = value.text { return "\(name) · \(headline)" }
            return headline
        case .systemVersion:
            let flag = value.flags.contains(.updateAvailable) ? " · MAJ dispo" : ""
            return "\(headline)\(flag)"
        default:
            guard options.showsLabel else { return headline + suffix }
            return "\(value.kind.descriptor.title) \(headline)\(suffix)"
        }
    }

    /// Secondary detail line for `.accessoryRectangular`: the goal, the split,
    /// the paired device — whatever adds context without repeating the headline.
    public static func detail(_ value: MetricValue, configuration: ComplicationConfiguration) -> String? {
        guard value.state == .ok else { return stateExplanation(value.state) }

        switch value.kind {
        case .sleepStages:
            let parts = value.components.prefix(3).map { component in
                "\(String(component.label.prefix(3))) \(duration(component.value, width: .compact))"
            }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")

        case .combinedBattery:
            guard let watch = value.secondary else { return nil }
            return "Watch \(integer(watch)) %"

        case .topApplication:
            return value.text

        case .deviceStorage:
            guard let total = value.secondary, let used = value.number else { return nil }
            let free = total * (1 - used / 100)
            return "\(decimal(free, fractionDigits: 1)) Go libres sur \(integer(total))"

        case .systemVersion:
            return value.flags.contains(.updateAvailable) ? "Mise à jour disponible" : "À jour"

        case .nextEvent:
            return value.text

        case .batteryTimeRemaining:
            return value.flags.contains(.charging) ? "Jusqu'à la charge complète" : "Avant décharge"

        case .airQuality:
            return airQualityBand(value.number ?? 0)

        case .ultravioletIndex:
            return uvBand(value.number ?? 0)

        default:
            guard let goal = configuration.goal, case .goal = value.kind.descriptor.scale else { return nil }
            let goalValue = MetricValue(kind: value.kind, number: goal)
            return "Objectif \(self.value(goalValue, width: .compact))"
        }
    }

    /// Accessibility string — always the full, unabbreviated truth.
    public static func accessibility(_ value: MetricValue) -> String {
        guard value.state == .ok else {
            return "\(value.kind.descriptor.title) : \(stateExplanation(value.state) ?? "indisponible")"
        }
        let headline = self.value(value, width: .expanded)
        let unitSuffix = unit(value).map { " \($0)" } ?? ""
        return "\(value.kind.descriptor.title) : \(headline)\(unitSuffix)"
    }

    public static func stateExplanation(_ state: MetricValue.State) -> String? {
        switch state {
        case .ok:              return nil
        case .needsPermission: return "Autorisation requise"
        case .unsupported:     return "Non disponible sur cet appareil"
        case .noData:          return "Aucune donnée aujourd'hui"
        case .failed:          return "Lecture impossible"
        }
    }

    // MARK: - Number shaping

    private static func placeholderGlyph(for state: MetricValue.State, width: Width) -> String {
        switch (state, width) {
        case (.needsPermission, .compact): return "–"
        case (.needsPermission, _):        return "Autoriser"
        default:                           return "–"
        }
    }

    static func count(_ number: Double, width: Width) -> String {
        guard width == .compact, number >= 10_000 else { return integer(number) }
        // 12 345 → "12,3 k": keeps four glyphs, which is what a circular slot affords.
        return decimal(number / 1_000, fractionDigits: number < 100_000 ? 1 : 0) + " k"
    }

    static func distance(_ metres: Double, width: Width) -> String {
        let usesMetric = Locale.current.measurementSystem != .us
        let measurement = Measurement(value: metres, unit: UnitLength.meters)

        if usesMetric {
            if metres >= 1_000 {
                let km = measurement.converted(to: .kilometers).value
                return decimal(km, fractionDigits: width == .compact ? 1 : 2) + " km"
            }
            return integer(metres) + " m"
        } else {
            let miles = measurement.converted(to: .miles).value
            return decimal(miles, fractionDigits: width == .compact ? 1 : 2) + " mi"
        }
    }

    static func minutes(_ totalMinutes: Double, width: Width) -> String {
        let value = Int(totalMinutes.rounded())
        guard value >= 60 else { return "\(value) min" }
        let hours = value / 60
        let remainder = value % 60
        if width == .compact { return remainder == 0 ? "\(hours) h" : "\(hours) h \(remainder)" }
        return remainder == 0 ? "\(hours) h" : "\(hours) h \(String(format: "%02d", remainder))"
    }

    /// Seconds → "7 h 22" / "47 min". Never "07:22", which reads as a clock time
    /// and is the single most common way a duration complication confuses people.
    static func duration(_ seconds: Double, width: Width) -> String {
        let total = Int(max(seconds, 0).rounded())
        let hours = total / 3600
        let mins = (total % 3600) / 60

        if hours == 0 { return "\(mins) min" }
        if width == .compact { return mins == 0 ? "\(hours) h" : "\(hours)h\(String(format: "%02d", mins))" }
        return mins == 0 ? "\(hours) h" : "\(hours) h \(String(format: "%02d", mins))"
    }

    /// Seconds until an event → "23 min", "1 h 05", "maintenant".
    static func relativeMinutes(_ seconds: Double, width: Width) -> String {
        if seconds <= 30 { return "maintenant" }
        if seconds < 3600 { return "\(Int((seconds / 60).rounded())) min" }
        return duration(seconds, width: width)
    }

    // `FormatStyle` rather than `NumberFormatter`: providers format on background
    // tasks while views format on the main actor, and a shared NumberFormatter
    // whose fraction digits are reconfigured per call is not thread-safe. The
    // format styles are value types, so there is nothing to share and nothing to
    // race on — and no per-call allocation either.

    static func integer(_ number: Double) -> String {
        number.rounded().formatted(.number.precision(.fractionLength(0)))
    }

    static func decimal(_ number: Double, fractionDigits: Int) -> String {
        number.formatted(.number.precision(.fractionLength(fractionDigits)))
    }

    static func signedDecimal(_ number: Double, fractionDigits: Int) -> String {
        let body = decimal(abs(number), fractionDigits: fractionDigits)
        if number > 0 { return "+" + body }
        if number < 0 { return "−" + body }   // U+2212, matches Health's typography
        return body
    }

    // MARK: - Qualitative bands

    public static func airQualityBand(_ aqi: Double) -> String {
        switch aqi {
        case ..<51:   return "Bonne"
        case ..<101:  return "Moyenne"
        case ..<151:  return "Médiocre"
        case ..<201:  return "Mauvaise"
        case ..<301:  return "Très mauvaise"
        default:      return "Dangereuse"
        }
    }

    public static func uvBand(_ index: Double) -> String {
        switch index {
        case ..<3:  return "Faible"
        case ..<6:  return "Modéré"
        case ..<8:  return "Élevé"
        case ..<11: return "Très élevé"
        default:    return "Extrême"
        }
    }

}
