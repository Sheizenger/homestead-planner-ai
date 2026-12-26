import Foundation

/// What stands on the boundary.
public enum FenceStyle: String, CaseIterable, Codable, Sendable {
    /// Posts and three rails: what a boundary was always drawn as.
    case rails
    case picket, boards, metal, mesh, hedge, stone
    /// Nothing at all: the plot runs into the country round it.
    case none

    public var heightM: Double {
        switch self {
        case .rails: return 1.25
        case .picket: return 1.1
        case .boards, .metal: return 1.8
        case .mesh: return 1.5
        case .hedge: return 1.5
        case .stone: return 0.9
        case .none: return 0
        }
    }

    /// Whether the neighbours can see through it.
    public var isSolid: Bool { self == .boards || self == .metal }

    /// Hours a year to look after a metre. A hedge is cut twice in a summer;
    /// timber is painted or oiled every few years.
    public var hoursPerM: Double {
        switch self {
        case .hedge: return 0.16
        case .picket, .boards: return 0.04
        case .rails: return 0.02
        case .metal, .mesh, .stone: return 0.005
        case .none: return 0
        }
    }

    /// Dollars to put up a metre, and to keep it a year. Rough, like every
    /// other price here; the hedge is young plants, not a grown one.
    public var costPerM: (install: Double, annual: Double) {
        switch self {
        case .rails: return (18, 0.5)
        case .picket: return (32, 1.1)
        case .boards: return (48, 1.3)
        case .metal: return (42, 0.4)
        case .mesh: return (20, 0.3)
        case .hedge: return (28, 1.2)
        case .stone: return (190, 0.6)
        case .none: return (0, 0)
        }
    }
}

/// How the plot is closed off, and how one gets in.
public struct Enclosure: Equatable, Codable, Sendable {
    public var style: FenceStyle
    /// Along the road, where that is to be something else: a hedge or pickets
    /// to look at in front of a plain fence behind.
    public var street: FenceStyle?
    /// A gate for people opposite the front door, when the gate for the car
    /// is somewhere else.
    public var hasWicket: Bool

    public init(style: FenceStyle = .rails, street: FenceStyle? = nil, hasWicket: Bool = true) {
        self.style = style
        self.street = street
        self.hasWicket = hasWicket
    }
}

/// The ways into a plot.
public struct Entrances: Equatable, Sendable {
    /// Wide enough for a car; everyone's way in when there is no other.
    public var drive: Point
    /// Opposite the front door.
    public var walk: Point?
    /// The step across from the walk to the drive, so that nobody goes out
    /// into the road to get from the car to the door.
    var link: [Point] = []
    /// The door the walk leads to.
    var door: PathNetwork.Door?
}
