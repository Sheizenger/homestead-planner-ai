import Foundation

/// The animals a homestead can keep, and what each asks for and gives back.
///
/// Goats and hens came with the web app and are worked out where they always
/// were; everything since is a row here, so that one more kind of animal is
/// one more row and its two entries in the catalogue.
public struct Livestock: Equatable, Sendable, Identifiable {
    /// The word a brief uses for it.
    public let key: String
    /// How many of what is being counted.
    public let label: String
    /// A roof of its own, where the ground they live on has none.
    public let shelter: String?
    /// Where they live. The head count is written on it.
    public let ground: String
    /// How many the catalogue's size is meant for.
    public let usual: Int
    /// The step a counter goes in.
    public let step: Int
    let keep: Keep?

    public var id: String { key }
    public var typeIds: [String] { [shelter, ground].compactMap { $0 } }

    /// Yearly, for one head.
    struct Keep: Equatable, Sendable {
        let produce: String
        let kilograms: Double
        let kilocaloriesPerKilogram: Double
        let litresPerDay: Double
        /// Hay or grain, bought or grown elsewhere.
        let feedKilograms: Double
        let fixedHours: Double
        let hours: Double
    }

    public static let all: [Livestock] = [
        Livestock(key: "goats", label: "Goats", shelter: "goat-shelter", ground: "goat-paddock", usual: 4, step: 1, keep: nil),
        Livestock(key: "poultry", label: "Hens", shelter: nil, ground: "poultry-coop", usual: 8, step: 2, keep: nil),
        // Counted by the doe: four litters of six a year, 1.2 kg each dressed,
        // a fifth of it bone.
        Livestock(key: "rabbits", label: "Rabbits, does", shelter: nil, ground: "rabbit-hutches", usual: 3, step: 1, keep: Keep(
            produce: "Rabbit meat", kilograms: 28, kilocaloriesPerKilogram: 1_100, litresPerDay: 1, feedKilograms: 200, fixedHours: 60, hours: 18
        )),
        // Bought young in spring and gone by winter: six months, 110 kg alive,
        // 75 kg dressed.
        Livestock(key: "pigs", label: "Pigs, for a season", shelter: nil, ground: "pigsty", usual: 2, step: 1, keep: Keep(
            produce: "Pork", kilograms: 75, kilocaloriesPerKilogram: 2_600, litresPerDay: 4, feedKilograms: 300, fixedHours: 50, hours: 40
        )),
        // A family cow, dry for two months of the year. A small pasture is
        // somewhere to walk: nearly all she eats is hay.
        Livestock(key: "cows", label: "Cows", shelter: "cow-byre", ground: "cow-pasture", usual: 1, step: 1, keep: Keep(
            produce: "Cow’s milk", kilograms: 4_000, kilocaloriesPerKilogram: 620, litresPerDay: 60, feedKilograms: 4_500, fixedHours: 300, hours: 250
        )),
    ]

    public static func of(_ key: String) -> Livestock? { all.first { $0.key == key } }
    /// Who lives on this kind of ground.
    public static func on(_ typeId: String) -> Livestock? { all.first { $0.ground == typeId } }

    /// Open ground with a fence round it, rather than something built.
    public static let pastures: Set<String> = ["goat-paddock", "cow-pasture"]
    static let shelters: Set<String> = ["goat-shelter", "poultry-coop", "rabbit-hutches", "pigsty", "cow-byre"]
    /// Shelters the web app's rules never heard of; they go by the goats'.
    static let newShelters = ["rabbit-hutches", "pigsty", "cow-byre"]
}
