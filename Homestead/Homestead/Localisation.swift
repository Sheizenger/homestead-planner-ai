//
//  Localisation.swift
//  Homestead
//
//  Every word on screen goes through `L`, keyed by its English. The engine
//  speaks English only — it has no idea what language is on screen — so its
//  labels and rule texts are translated here, from the same catalog.
//  `LocalisationTests` fails on a key without a Russian entry.
//

import Foundation
import HomesteadEngine

nonisolated func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

nonisolated func L(_ key: String, _ arguments: CVarArg...) -> String {
    String(format: NSLocalizedString(key, comment: ""), locale: .current, arguments: arguments)
}

enum Format {
    static func number(_ value: Double, digits: Int = 0) -> String {
        value.formatted(.number.precision(.fractionLength(digits)))
    }

    /// Two or three figures that matter, not a column of them: nobody's
    /// potato harvest is known to the kilogram.
    static func rough(_ value: Double) -> String {
        let step = value >= 10_000 ? 100.0 : value >= 1_000 ? 10 : 1
        return number((value / step).rounded() * step, digits: value > 0 && value < 10 ? 1 : 0)
    }

    static func percent(_ share: Double) -> String {
        share.formatted(.percent.precision(.fractionLength(0)))
    }

    /// The plan is kept in metres; a US reader is shown feet, and the rest
    /// that goes with them.
    static let isUS = Locale.current.measurementSystem == .us
    static let lengthUnit = isUS ? L("ft") : L("m"), lengthFactor = isUS ? 3.28084 : 1
    static let areaUnit = isUS ? L("sq ft") : L("m²"), areaFactor = isUS ? 10.7639 : 1

    static func area(_ m2: Double) -> String { number(m2 * areaFactor) + " " + areaUnit }
    static func metres(_ m: Double) -> String { number(m * lengthFactor, digits: 1) + " " + lengthUnit }

    /// The size of a plot the way it is spoken of: ares and hectares, or acres.
    static func acreage(_ m2: Double) -> String {
        isUS ? L("%@ acres", number(m2 / 4_046.86, digits: 2)) : L("%@ ares · %@ ha", number(m2 / 100, digits: 1), number(m2 / 10_000, digits: 2))
    }

    static func volume(_ m3: Double, digits: Int? = nil) -> String {
        if isUS { return L("%@ gal", rough(m3 * 264.172)) }
        return L("%@ m³", digits.map { number(m3, digits: $0) } ?? rough(m3))
    }

    static func weight(_ kg: Double) -> String { isUS ? L("%@ lb", rough(kg * 2.20462)) : L("%@ kg", rough(kg)) }

    static func symbol(_ currency: CurrencyCode) -> String { Currency.symbols[currency] ?? currency.rawValue }

    static func money(_ usd: Double, in currency: CurrencyCode) -> String {
        let value = Currency.convert(fromUsd: usd, to: currency)
        let step = value >= 100_000 ? 1_000.0 : value >= 10_000 ? 100 : 10
        return ((value / step).rounded() * step).formatted(.currency(code: currency.rawValue).precision(.fractionLength(0)))
    }
}

extension PlanObject {
    var title: String { L(label) }
}

extension ObjectLibrary.Entry {
    /// Side by side in a list, two houses have to be told apart.
    var title: String { id == "house-l" ? L("L-shaped house") : L(label) }
}

extension Warning {
    /// The message in the user's language, put back together from what it is
    /// about: the engine sends the rule and the two objects as well as the
    /// finished English sentence.
    var localisedMessage: String {
        func name(_ key: String) -> String {
            guard let id = messageParams?[key]?.stringValue else { return "" }
            return L(ObjectLibrary[id]?.label ?? id)
        }
        func text(_ key: String) -> String { messageParams?[key]?.stringValue ?? "" }
        func whole(_ key: String) -> Int { Int(messageParams?[key]?.doubleValue ?? 0) }
        let rule = messageParams?["ruleId"]?.stringValue ?? ""

        switch messageKey {
        case "warning.pair":
            guard let message = WarningTexts.pairs[rule] else { return message }
            return L("%@ and %@", name("subjectType"), name("relatedType")) + ". " + L(message)
        case "warning.single":
            guard let message = WarningTexts.setbacks[rule] else { return message }
            return (name("subjectType") + " " + L(message)).replacingOccurrences(of: " :", with: ":")
        case "warning.overlap":
            return L("%@ and %@ overlap.", name("subjectType"), name("relatedType"))
        case "warning.containmentRequired":
            return L("%@ needs a fence round it.", name("subjectType"))
        case "warning.unplaced":
            return L("%@ didn’t fit: no spot keeps the required distances. Try a larger plot, or ask for less.", name("itemType"))
        case "warning.unplacedDry":
            return L("%@ needs water beside it, and this plot has none. Set a waterfront, or leave it out.", name("itemType"))
        case "warning.householdArea":
            return L("%lld people living off the land need around %@ m²; this plot is %@ m² short.", whole("household"), text("recommended"), text("shortfall"))
        case "warning.climateCropFit":
            guard let message = WarningTexts.crops[text("crop")] else { return message }
            return L(message)
        case "warning.ripening":
            guard whole("percent") >= 10 else { return L("%@ will not ripen here: the summer is too short or the winter too hard. A greenhouse is surer.", name("itemType")) }
            return L("%@ seldom ripens here. Choose hardy, early sorts and count on about %lld%% of a full crop.", name("itemType"), whole("percent"))
        case "warning.shade":
            return L("%1$@: about %2$lld%% of it is in shadow at noon in spring and autumn, and gives less for it.", name("itemType"), whole("percent"))
        case "warning.aboveWell":
            return L("%1$@ is %2$@ m uphill of the well and near it: what soaks in there runs towards the water you drink.", name("itemType"), text("drop"))
        case "warning.hydroInfeasible":
            return L("The water here is too slow and too level for a turbine to make useful power.")
        case "warning.septicUphill":
            return L("The septic system is %@ m uphill of the house: waste won’t drain to it without a pump.", text("drop"))
        case "warning.overallocated":
            return L("The plan is %lld%% bigger than the plot.", whole("percent"))
        case "warning.builtShare":
            return L("Buildings take up %1$lld%% of the plot. SP 53.13330 advises no more than %2$lld%%.", whole("percent"), whole("most"))
        case "warning.hardShare":
            return L("Buildings and paving together take up %1$lld%% of the plot. SP 53.13330 advises no more than %2$lld%%.", whole("percent"), whole("most"))
        case "warning.nearCapacity":
            return L("Over nine tenths of the plot is taken, which leaves little room to change your mind.")
        default:
            return message
        }
    }
}

/// Rule texts by rule id, across every region.
private enum WarningTexts {
    static let pairs: [String: String] = Dictionary(
        RegulatoryRegion.allCases.flatMap { Constraints.all(for: $0) }.map { ($0.id, $0.message) }, uniquingKeysWith: { first, _ in first }
    )
    static let setbacks: [String: String] = Dictionary(
        RegulatoryRegion.allCases.flatMap { Constraints.boundarySetbacks(for: $0) }.map { ($0.id, $0.message) }, uniquingKeysWith: { first, _ in first }
    )
    static let crops: [String: String] = [
        "grain": "Grain will need watering here to give a reasonable harvest.",
        "orchard": "Most fruit trees need more water than this climate gives them.",
        "berries": "Most berries prefer it cooler and wetter than it is here.",
        "potato": "Potatoes do better where it is cooler: expect less, or water them.",
    ]
}

/// The engine's reasons for putting something where it is, in words.
enum Reasons {
    static func sentences(for object: PlanObject) -> [String] {
        guard case let .array(tokens)? = object.metadata["rationaleTokens"] else { return [] }
        return tokens.compactMap(\.stringValue).compactMap { sentence($0) }
    }

    private static func sentence(_ token: String) -> String? {
        let parts = token.split(separator: ":", maxSplits: 1).map(String.init)
        let other = parts.count > 1 ? L(ObjectLibrary[parts[1]]?.label ?? parts[1]) : ""
        switch parts[0] {
        case "onWater": return L("On the water")
        case "roofMounted": return L("On the house roof, taking up no ground")
        case "byTheGate": return L("By the gate, so the drive is short")
        case "accessClose": return L("A short walk from the house")
        case "backYard": return L("Behind the house, away from the road")
        case "roadFacing": return L("Facing the road")
        case "boundaryClear": return L("Clear of the boundary")
        case "sunClear": return L("Nothing shades it")
        case "downhill": return L("Downhill of the house, so it drains by itself")
        case "near": return L("Close to: %@", other)
        default: return nil
        }
    }
}
