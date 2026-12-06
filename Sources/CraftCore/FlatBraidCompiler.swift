import Foundation

/// The only parameters the flat braid compiler supports. A future harness may propose these
/// values; it never constructs operations itself.
public struct FlatBraidParameters: Codable, Equatable, Sendable {
    public let crossings: Int
    public init(crossings: Int) { self.crossings = crossings }
}

/// Deterministic procedural compiler: parameters in, validated recipe out, or an error.
/// It computes crossing order only. Lengths, tension and material quantities are not
/// computed because no physical measurements exist to calibrate them.
public enum FlatBraidCompiler {
    public static func compile(_ parameters: FlatBraidParameters) throws -> CraftRecipe {
        guard FlatBraidRules.supportedCrossings.contains(parameters.crossings) else {
            throw RecipeError.crossingCountOutOfRange(parameters.crossings)
        }
        var state = Arrangement.initial
        var operations: [CrossingOperation] = []
        for i in 0..<parameters.crossings {
            let from = FlatBraidRules.outerLane(forOperation: i)
            let next = state.crossing(from: from)
            operations.append(CrossingOperation(index: i, dependsOn: i == 0 ? nil : i - 1, from: from,
                                                over: state[from], under: state[.centre], pre: state, post: next))
            state = next
        }
        let recipe = CraftRecipe(technique: .flatBraid3, title: "Three-strand flat braid", anchor: .heldTogetherAtTop,
                                 initial: .initial, operations: operations, physicalValidation: .notPerformed)
        try RecipeValidator.validate(recipe)
        return recipe
    }
}
