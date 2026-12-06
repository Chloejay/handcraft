import Foundation

// A deliberately narrow IR: three strand flat braid, not a general rope simulator.
public enum Strand: String, CaseIterable, Codable, Hashable, Sendable { case a, b, c }
public enum Side: String, Codable, Sendable { case left, right }
public struct Crossing: Codable, Equatable, Sendable {
    public let side: Side
    public let before: [Strand]
    public let after: [Strand]
    public let over: Strand
    public let under: Strand
}
public enum RecipeError: Error, Equatable { case invalidCount, invalidInitialState, invalidCrossing(Int) }
public struct CraftRecipe: Codable, Equatable, Sendable {
    public let title: String
    public let initial: [Strand]
    public let crossings: [Crossing]
    public static func flatBraid(count: Int) throws -> CraftRecipe {
        guard (1...24).contains(count) else { throw RecipeError.invalidCount }
        var state = Strand.allCases
        var operations: [Crossing] = []
        for i in 0..<count {
            let side: Side = i.isMultiple(of: 2) ? .left : .right
            let outer = side == .left ? 0 : 2
            let before = state
            state.swapAt(outer, 1)
            operations.append(Crossing(side: side, before: before, after: state, over: before[outer], under: before[1]))
        }
        let recipe = CraftRecipe(title: "The three-strand braid", initial: Strand.allCases, crossings: operations)
        try recipe.validate()
        return recipe
    }
    public func validate() throws {
        guard (1...24).contains(crossings.count) else { throw RecipeError.invalidCount }
        guard initial.count == 3, Set(initial) == Set(Strand.allCases) else { throw RecipeError.invalidInitialState }
        var state = initial
        for (i, op) in crossings.enumerated() {
            let expected: Side = i.isMultiple(of: 2) ? .left : .right
            let outer = expected == .left ? 0 : 2
            var next = state
            next.swapAt(outer, 1)
            guard op.side == expected, op.before == state, op.after == next, op.over == state[outer], op.under == state[1] else { throw RecipeError.invalidCrossing(i) }
            state = next
        }
    }
    public func instruction(at index: Int) -> String? {
        guard crossings.indices.contains(index) else { return nil }
        let op = crossings[index]
        return "Move strand \(op.over.rawValue.uppercased()) from the \(op.side.rawValue) over strand \(op.under.rawValue.uppercased()) into the centre."
    }
}
