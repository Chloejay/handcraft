import Foundation

/// The rules of `TechniqueID.flatBraid3`, version 1. The compiler applies them; the validator enforces them.
public enum FlatBraidRules {
    /// Crossing counts the compiler and validator accept. Longer recipes are rejected, not truncated.
    public static let supportedCrossings = 1...24

    /// Crossings alternate outer lanes, starting from the left.
    public static func outerLane(forOperation index: Int) -> Lane { index.isMultiple(of: 2) ? .left : .right }
}

public enum RecipeError: Error, Equatable, Sendable {
    case unsupportedSchemaVersion(Int)
    case unsupportedTechnique(TechniqueID)
    case crossingCountOutOfRange(Int)
    case invalidInitialArrangement
    case operationOutOfOrder(Int)
    case brokenDependency(Int)
    case discontinuousState(Int)
    case wrongOuterLane(Int)
    case wrongOverStrand(Int)
    case wrongUnderStrand(Int)
    case invalidPostState(Int)
    case physicalReviewWithoutEvidence
}

/// Computational validation of a recipe. It proves internal consistency of the IR:
/// strand identity, crossing order, operation dependencies and state transitions.
/// It says nothing about whether real cord behaves as drawn; see `PhysicalValidation`.
public enum RecipeValidator {
    public static func validate(_ recipe: CraftRecipe) throws {
        guard recipe.schemaVersion == CraftRecipe.schemaVersion else { throw RecipeError.unsupportedSchemaVersion(recipe.schemaVersion) }
        guard recipe.technique == .flatBraid3 else { throw RecipeError.unsupportedTechnique(recipe.technique) }
        guard FlatBraidRules.supportedCrossings.contains(recipe.operations.count) else {
            throw RecipeError.crossingCountOutOfRange(recipe.operations.count)
        }
        guard recipe.initial.isPermutation else { throw RecipeError.invalidInitialArrangement }

        var state = recipe.initial
        for (i, op) in recipe.operations.enumerated() {
            guard op.index == i else { throw RecipeError.operationOutOfOrder(i) }
            guard op.dependsOn == (i == 0 ? nil : i - 1) else { throw RecipeError.brokenDependency(i) }
            guard op.pre == state else { throw RecipeError.discontinuousState(i) }
            guard op.from == FlatBraidRules.outerLane(forOperation: i) else { throw RecipeError.wrongOuterLane(i) }
            guard op.over == state[op.from] else { throw RecipeError.wrongOverStrand(i) }
            guard op.under == state[.centre] else { throw RecipeError.wrongUnderStrand(i) }
            let next = state.crossing(from: op.from)
            guard op.post == next else { throw RecipeError.invalidPostState(i) }
            state = next
        }

        if case .reviewed(let evidence) = recipe.physicalValidation {
            let complete = evidence.allSatisfy { !$0.reference.isEmpty && !$0.reviewer.isEmpty && !$0.date.isEmpty }
            guard !evidence.isEmpty, complete else { throw RecipeError.physicalReviewWithoutEvidence }
        }
    }
}
