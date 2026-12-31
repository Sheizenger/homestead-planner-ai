import Foundation

/// Translates a brief into footprint-sized program items, ported from
/// `src/engine/sizing.ts`. Pure and array-driven throughout — order here is
/// the order objects get placed in, so it has to match the TypeScript
/// iteration exactly, not just its final set of items.
public enum Sizing {
    public struct ProgramItem: Equatable, Sendable {
        public var typeId: String
        public var size: Size
        /// How many separate instances to place — e.g. two berry rows.
        public var count: Int
        public var metadata: [String: JSONValue]
    }

    private static let cropToType: [String: String] = [
        "potato": "potato-area",
        "grain": "grain-field",
        "vegetable": "vegetable-area",
        "berries": "berry-rows",
        "orchard": "orchard-trees",
        "vineyard": "vineyard",
        "hay": "hay-meadow",
        "woodlot": "woodlot",
        "greenhouse": "greenhouse",
        "hydroponic": "hydroponic-tower",
        "raised-beds": "raised-beds",
        "vertical-beds": "vertical-beds",
    ]

    private static let infraToTypes: [String: [String]] = [
        "solar": ["solar-array", "battery-room", "inverter-room"],
        "well": ["well", "pump"],
        "septic": ["septic"],
        "water-tank": ["water-tank"],
        "generator": ["generator"],
        "compost": ["compost"],
        "cellar": ["cellar"],
        "woodshed": ["woodshed"],
        "garage": ["garage"],
        "barn": ["barn"],
        "pool": ["pool"],
        "gazebo": ["gazebo"],
        "apiary": ["apiary"],
        "banya": ["banya"],
        "smokehouse": ["smokehouse"],
        "workshop": ["workshop"],
        "rainwater-cistern": ["rainwater-cistern"],
        "dock": ["dock"],
        "micro-hydro": ["micro-hydro"],
    ]

    /// One term a brief can ask for, and the catalog entries it expands to.
    /// The UI enumerates these rather than hardcoding its own copy of the
    /// vocabulary: a picker offering "chicken" or "goat" silently produces
    /// nothing, because `buildProgram` only matches `poultry` and `goats`.
    /// The label comes from the catalog too, so there is no second list of
    /// display names to drift out of sync.
    public struct VocabularyTerm: Equatable, Sendable, Identifiable {
        public let key: String
        public let typeIds: [String]

        public var id: String { key }
        public var label: String {
            typeIds.compactMap { ObjectLibrary[$0]?.label }.first ?? key
        }
    }

    /// Sorted by key purely for stable presentation — generation order comes
    /// from the order terms appear in the brief, not from this.
    public static var cropVocabulary: [VocabularyTerm] {
        cropToType
            .map { VocabularyTerm(key: $0.key, typeIds: [$0.value]) }
            .sorted { $0.key < $1.key }
    }

    public static var infrastructureVocabulary: [VocabularyTerm] {
        infraToTypes
            .map { VocabularyTerm(key: $0.key, typeIds: $0.value) }
            .sorted { $0.key < $1.key }
    }

    /// `buildProgram`'s animal switch, which is hardcoded rather than
    /// table-driven — `animalVocabularyMatchesBuildProgram` holds these two
    /// against it so a new case there can't silently miss the UI.
    public static let animalVocabulary: [VocabularyTerm] = Livestock.all.map { VocabularyTerm(key: $0.key, typeIds: $0.typeIds) }

    private static let modeScale: [PlanningMode: Double] = [
        .productionMax: 1.3,
        .minimumMaintenance: 0.75,
        .beautyBalanced: 1.0,
        .safetyFirst: 0.9,
    ]

    private static let houseSizeScale: [HouseSizePreset: Double] = [
        .small: 0.55,
        .medium: 1,
        .large: 1.65,
    ]

    /// Square metres of rooms a house of this size has, all storeys together.
    public static func houseArea(_ preset: HouseSizePreset, shape: HouseShape) -> Double {
        let size = ObjectLibrary[shape == .lshape ? "house-l" : "house"]!.defaultSize
        let box = Transform(x: 0, y: 0, width: size.width, height: size.height)
        return (shape == .lshape ? LShape.area(of: box) : size.width * size.height) * (houseSizeScale[preset] ?? 1)
    }

    /// Staple crops (potato/grain/vegetable) scale to household subsistence
    /// need and are held level across modes; surplus/quality-of-life zones
    /// (orchard, berries, vineyard, greenhouse) are what "production-max"
    /// actually grows. Keeping the split legible instead of inflating
    /// everything uniformly is deliberate — the latter starved orchard space
    /// in testing.
    private static func perPersonScale(_ householdSize: Int, base: Double) -> Double {
        base * min(1.8, max(0.6, Double(householdSize) / 3))
    }

    public static func buildProgram(_ inputs: StructuredInputs, mode: PlanningMode) -> [ProgramItem] {
        var items: [ProgramItem] = []
        let foodModeScale = modeScale[mode] ?? 1

        /// As large as it was said to be, where that was said.
        func add(_ key: String, _ item: ProgramItem) { items.append(asked(item, inputs.sizes?[key])) }
        func isUnwanted(_ key: String) -> Bool { inputs.without?.contains(key) == true }
        /// Unasked, unless there is a word for or against it.
        func comes(_ key: String, _ usually: Bool) -> Bool { inputs.infrastructure.contains(key) || usually && !isUnwanted(key) }

        let houseTypeId = inputs.houseShape == .lshape ? "house-l" : "house"
        // The same rooms on two storeys stand on half the ground.
        let floors = inputs.houseFloors ?? 1
        if !isUnwanted("house") {
            let house = sized(houseTypeId, scale: (houseSizeScale[inputs.houseSizePreset] ?? 1) / Double(max(1, floors)), metadata: floors > 1 ? ["floors": .number(Double(floors))] : [:])
            // An area of a house is of all its floors, two sides are of the ground.
            items.append(asked(house, inputs.sizes?["house"].map { $0.count == 1 ? [$0[0] / Double(max(1, floors))] : $0 }))
        }
        if comes("patio", inputs.aestheticPreference >= 35 && !isUnwanted("house")) { add("patio", sized("patio", scale: 1)) }
        if comes("shed", true) { add("shed", sized("shed", scale: 1)) }

        let staples: Set<String> = ["potato-area", "grain-field", "vegetable-area"]
        for crop in inputs.crops {
            guard let typeId = cropToType[crop] else { continue }
            let scale = staples.contains(typeId)
                ? perPersonScale(inputs.householdSize, base: 1)
                : foodModeScale
            add(crop, sized(typeId, scale: scale))
        }

        for animal in inputs.animals {
            switch animal.type {
            case "goats" where animal.count > 0:
                let paddockScale = max(1, Double(animal.count) / 4)
                items.append(sized("goat-shelter", scale: max(1, Double(animal.count) / 4) * 0.9))
                items.append(sized(
                    "goat-paddock",
                    scale: paddockScale,
                    metadata: ["animalCount": .number(Double(animal.count)), "animalType": "goats"]
                ))
            case "poultry" where animal.count > 0:
                items.append(sized(
                    "poultry-coop",
                    scale: max(1, Double(animal.count) / 8),
                    metadata: ["animalCount": .number(Double(animal.count)), "animalType": "poultry"]
                ))
            default:
                guard let kind = Livestock.of(animal.type), animal.count > 0 else { break }
                let scale = max(1, Double(animal.count) / Double(kind.usual))
                if let shelter = kind.shelter { items.append(sized(shelter, scale: scale)) }
                items.append(sized(kind.ground, scale: scale, metadata: ["animalCount": .number(Double(animal.count)), "animalType": .string(kind.key)]))
            }
        }

        for infra in inputs.infrastructure {
            guard let typeIds = infraToTypes[infra] else { continue }
            // The size of a sun array is of the panels and not of the batteries.
            for (n, typeId) in typeIds.enumerated() { if n == 0 { add(infra, sized(typeId, scale: 1)) } else { items.append(sized(typeId, scale: 1)) } }
        }

        // Compost is near-universal once any food production is requested.
        if !inputs.crops.isEmpty, !inputs.infrastructure.contains("compost"), !isUnwanted("compost") {
            items.append(sized("compost", scale: 1))
        }

        return items
    }

    /// What a plan has on it without being asked for.
    public static let unasked = ["house", "patio", "shed", "compost"]

    /// `item` at the size it was said to have, no smaller than it can be.
    private static func asked(_ item: ProgramItem, _ metres: [Double]?) -> ProgramItem {
        guard let metres, let first = metres.first, first > 0, let least = ObjectLibrary[item.typeId]?.minimumSize else { return item }
        var item = item
        if metres.count > 1 {
            item.size = Size(width: metres[0], height: metres[1])
        } else {
            let whole = item.typeId == "house-l" ? LShape.area(of: Transform(x: 0, y: 0, width: item.size.width, height: item.size.height)) : item.size.width * item.size.height
            let scale = (first / whole).squareRoot()
            item.size = Size(width: item.size.width * scale, height: item.size.height * scale)
        }
        item.size = Size(width: min(150, max(least.width, item.size.width)), height: min(150, max(least.height, item.size.height)))
        return item
    }

    /// How large one of these would be, asked for on this plot by these people.
    public static func wanted(_ typeId: String, for inputs: StructuredInputs, on plot: Plot) -> Size? {
        guard let usual = ObjectLibrary[typeId]?.defaultSize else { return nil }
        let program = buildProgram(inputs, mode: .beautyBalanced).filter { $0.typeId != typeId } + [ProgramItem(typeId: typeId, size: usual, count: 1, metadata: [:])]
        return tuned(program, for: inputs, on: plot).last?.size
    }

    /// What goes by need and not by a usual size: panels by the power the home
    /// will use and the sun it gets, a meadow by who eats the hay, and trees by
    /// how much land there is.
    static func tuned(_ program: [ProgramItem], for inputs: StructuredInputs, on plot: Plot) -> [ProgramItem] {
        var plot = plot
        plot.climateZone = inputs.climateZone
        let land = Polygon.area(plot.boundary)
        func scaled(_ item: ProgramItem, to area: Double) -> ProgramItem {
            guard let least = ObjectLibrary[item.typeId]?.minimumSize else { return item }
            var item = item
            let scale = (area / (item.size.width * item.size.height)).squareRoot()
            item.size = Size(width: max(least.width, item.size.width * scale), height: max(least.height, item.size.height * scale))
            return item
        }
        // What was given a size has it.
        let named = Set((inputs.sizes ?? [:]).keys.compactMap { cropToType[$0] ?? infraToTypes[$0]?.first })
        return program.map { item in
            if named.contains(item.typeId) { return item }
            switch item.typeId {
            case "solar-array":
                // And hot water, by a heat pump or half of it.
                let people = Double(max(1, inputs.householdSize))
                let isHoused = program.contains { ObjectLibrary.houseTypeIDs.contains($0.typeId) }
                let use = program.reduce(isHoused || inputs.without?.contains("house") != true ? Statistics.everydayPower(people: people, in: plot) + 320 * people : 150) { (sum: Double, other: ProgramItem) -> Double in
                    let area = other.size.width * other.size.height
                    return sum + (["pool": 1_100, "workshop": 350, "barn": 150, "greenhouse": area * 6, "hydroponic-tower": area * 180][other.typeId] ?? 0)
                }
                // A little over, for the years to come and the panels' age; half
                // as much again where there is no grid to lean on.
                let peak = use * (inputs.gridPower ? 1.1 : 1.6) / Weather.of(plot).sunYear
                return scaled(item, to: min(90, max(12, peak / (0.21 * 0.95))))
            case "hay-meadow":
                let eaten = program.reduce(0.0) { $0 + (Statistics.hayEaten[$1.typeId] ?? 0) * ($1.metadata["animalCount"]?.doubleValue ?? 0) }
                let wanted = eaten > 0 ? eaten / (Statistics.hayPerM2 * Statistics.growth(on: plot, soil: inputs.soilType)) : 1_200
                return scaled(item, to: min(wanted, land * 0.3))
            case "woodlot": return scaled(item, to: min(5_000, land * 0.1))
            default: return item
            }
        }
    }

    /// The same program cut to the plot. Beds and pens give way first, all in
    /// the same proportion, because a smaller one of each is still a garden;
    /// buildings only when that is not enough, and the house not at all.
    static func fitted(_ program: [ProgramItem], to ground: Double) -> [ProgramItem] {
        func area(_ items: [ProgramItem]) -> Double { items.reduce(0) { $0 + $1.size.width * $1.size.height * Double($1.count) } }
        func gives(_ item: ProgramItem) -> Bool {
            guard let entry = ObjectLibrary[item.typeId] else { return false }
            return entry.category == .foodAnnual || entry.category == .foodPerennial || Livestock.pastures.contains(item.typeId)
        }
        func scaled(_ items: [ProgramItem], by share: Double) -> [ProgramItem] {
            items.map { item in
                guard let least = ObjectLibrary[item.typeId]?.minimumSize else { return item }
                var item = item
                item.size.width = max(least.width, item.size.width * share.squareRoot())
                item.size.height = max(least.height, item.size.height * share.squareRoot())
                return item
            }
        }
        // A little over half: the rest is paths, setbacks and the drive.
        let room = ground * 0.52
        guard area(program) > room else { return program }
        let house = program.filter { ObjectLibrary.houseTypeIDs.contains($0.typeId) }
        let growing = program.filter(gives), buildings = program.filter { !gives($0) && !ObjectLibrary.houseTypeIDs.contains($0.typeId) }
        let left = room - area(house)
        let forBuildings = area(buildings) > left / 2 ? scaled(buildings, by: max(0.55, left / 2 / area(buildings))) : buildings
        let forGrowing = growing.isEmpty ? [] : scaled(growing, by: min(1, max(0.12, (left - area(forBuildings)) / area(growing))))
        let smaller = forBuildings + forGrowing
        return program.map { item in smaller.first { $0.typeId == item.typeId && $0.metadata == item.metadata } ?? item }
    }

    private static func sized(_ typeId: String, scale: Double, metadata: [String: JSONValue] = [:]) -> ProgramItem {
        guard let entry = ObjectLibrary[typeId] else {
            preconditionFailure("'\(typeId)' is not in the object catalog")
        }
        let sqrtScale = scale.squareRoot()
        return ProgramItem(
            typeId: typeId,
            size: Size(
                width: max(entry.minimumSize.width, entry.defaultSize.width * sqrtScale),
                height: max(entry.minimumSize.height, entry.defaultSize.height * sqrtScale)
            ),
            count: 1,
            metadata: metadata
        )
    }
}
