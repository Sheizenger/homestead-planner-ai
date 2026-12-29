import Foundation

/// One thing that was done, and when.
public struct EditStep: Equatable, Sendable, Identifiable {
    public let id: Int
    public let name: String
    public let date: Date
}

/// What was done, in order, with the state before each step: undo, redo and
/// going back several steps at once are one thing seen from three sides.
///
/// The states share whatever they have in common, so a long history of a
/// large document costs little more than its changes. It still ends somewhere.
public struct EditHistory<State> {
    private var past: [(step: EditStep, before: State)] = []
    private var future: [(step: EditStep, after: State)] = []
    private var count = 0
    private let limit: Int

    public init(limit: Int = 200) { self.limit = limit }

    /// Oldest first; the last is what brought things to where they are.
    public var steps: [EditStep] { past.map(\.step) }
    /// What was undone and can be done again, the next first.
    public var undone: [EditStep] { future.reversed().map(\.step) }

    /// `joining` makes one step of a run of small changes, as a slider that is
    /// dragged makes: undoing it twenty times is no undo.
    public mutating func record(_ name: String, before: State, at date: Date = .now, joining: Bool = false) {
        if joining, future.isEmpty, let last = past.last, last.step.name == name, date.timeIntervalSince(last.step.date) < 1 {
            past[past.count - 1].step = EditStep(id: last.step.id, name: name, date: date)
            return
        }
        count += 1
        past.append((EditStep(id: count, name: name, date: date), before))
        if past.count > limit { past.removeFirst(past.count - limit) }
        future = []
    }

    /// The state to go back to, given the one there is now.
    public mutating func undo(from now: State) -> State? {
        guard let last = past.popLast() else { return nil }
        future.append((last.step, now))
        return last.before
    }

    public mutating func redo(from now: State) -> State? {
        guard let next = future.popLast() else { return nil }
        past.append((next.step, now))
        return next.after
    }

    /// To just after the step, wherever in the history it is. An id that is
    /// not in it changes nothing.
    public mutating func go(to id: EditStep.ID, from now: State) -> State? {
        var state = now, moved = false
        if past.contains(where: { $0.step.id == id }) {
            while past.last?.step.id != id, let before = undo(from: state) { state = before; moved = true }
        } else if future.contains(where: { $0.step.id == id }) {
            while past.last?.step.id != id, let after = redo(from: state) { state = after; moved = true }
        }
        return moved ? state : nil
    }

    public mutating func clear() { past = []; future = [] }
}
