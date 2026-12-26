import Foundation

/// Everything about a plan that follows from where its objects stand.
///
/// Generation computes these once. An edit used to leave them as they were —
/// move the barn and its path still ran to where the barn had been, its fence
/// stayed behind, and the bill charged for both — so every edit now asks for
/// them again.
public struct Derived: Equatable, Sendable {
    public var paths: [PathEntity]
    public var fences: [Fence]
    public var utilityNodes: [UtilityNode]
    public var zones: [Zone]

    public init(objects: [PlanObject], plot: Plot, mode: PlanningMode, policy: Constraints.SeparationPolicy = .corrected) {
        paths = PathsAndFences.synthesizePaths(objects: objects, plot: plot, policy: policy)
        fences = PathsAndFences.synthesizeFences(objects: objects, plot: plot, policy: policy)
        utilityNodes = UtilityConnections.computeNodes(objects)
        zones = FutureExpansionZone.build(plot: plot, objects: objects, mode: mode, policy: policy)
    }
}
