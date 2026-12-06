import Foundation

// Craft IR for one technique: the three-strand flat braid.
// This is a record of discrete crossing operations, not a rope or hand simulation.
// A `CraftRecipe` value is only produced by `FlatBraidCompiler` or by decoding,
// and both paths run `RecipeValidator`, so every recipe in memory has passed validation.

/// A technique and the version of its rules. Recipes for unknown techniques or versions are rejected.
public struct TechniqueID: Codable, Hashable, Sendable {
    public let name: String
    public let version: Int

    public static let flatBraid3 = TechniqueID(name: "flat-braid-3", version: 1)
}

/// Stable identity of a physical strand, independent of where it currently lies.
public enum Strand: String, CaseIterable, Codable, Hashable, Sendable {
    case a, b, c
    public var label: String { rawValue.uppercased() }
}

/// A working position, seen from above with the anchor at the top.
public enum Lane: Int, CaseIterable, Codable, Hashable, Sendable {
    case left = 0, centre = 1, right = 2
    public var name: String {
        switch self {
        case .left: "left"
        case .centre: "centre"
        case .right: "right"
        }
    }
}

/// Which strand lies in each lane, left to right. A valid arrangement is a permutation of all strands.
public struct Arrangement: Codable, Hashable, Sendable {
    public let strands: [Strand]

    public init(_ strands: [Strand]) { self.strands = strands }

    public static let initial = Arrangement(Strand.allCases)

    public var isPermutation: Bool { strands.count == Strand.allCases.count && Set(strands) == Set(Strand.allCases) }
    public subscript(lane: Lane) -> Strand { strands[lane.rawValue] }
    public func lane(of strand: Strand) -> Lane? { strands.firstIndex(of: strand).flatMap(Lane.init(rawValue:)) }

    /// The arrangement after the strand in `outer` crosses into the centre.
    public func crossing(from outer: Lane) -> Arrangement {
        var next = strands
        next.swapAt(outer.rawValue, Lane.centre.rawValue)
        return Arrangement(next)
    }

    public init(from decoder: Decoder) throws { strands = try decoder.singleValueContainer().decode([Strand].self) }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(strands)
    }
}

/// How the free ends are held before the first crossing. Only one anchor is modelled.
public enum Anchor: String, Codable, Sendable {
    /// All three strands are held together above the first crossing. How they are secured is not specified.
    case heldTogetherAtTop
}

/// One crossing: the strand in an outer lane passes over the centre strand and takes its place.
/// `pre` and `post` record the full arrangement so every step can be checked and rendered on its own.
public struct CrossingOperation: Codable, Equatable, Sendable {
    public let index: Int
    /// The operation whose `post` state this operation starts from; nil only for the first.
    public let dependsOn: Int?
    public let from: Lane
    public let over: Strand
    public let under: Strand
    public let pre: Arrangement
    public let post: Arrangement
}

/// Evidence that a recipe was reproduced with real material. None exists yet for any recipe.
public struct PhysicalEvidence: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case photograph, reviewerNote, measurement }
    public let kind: Kind
    public let reference: String
    public let reviewer: String
    public let date: String
}

/// Computational validation proves only that the IR is internally consistent.
/// Physical validation needs recorded evidence from a real build and review.
public enum PhysicalValidation: Codable, Equatable, Sendable {
    case notPerformed
    case reviewed([PhysicalEvidence])
}

public struct CraftRecipe: Codable, Equatable, Sendable {
    public static let schemaVersion = 1

    public let schemaVersion: Int
    public let technique: TechniqueID
    public let title: String
    public let anchor: Anchor
    public let initial: Arrangement
    public let operations: [CrossingOperation]
    public let physicalValidation: PhysicalValidation

    init(schemaVersion: Int = CraftRecipe.schemaVersion, technique: TechniqueID, title: String, anchor: Anchor,
         initial: Arrangement, operations: [CrossingOperation], physicalValidation: PhysicalValidation) {
        self.schemaVersion = schemaVersion
        self.technique = technique
        self.title = title
        self.anchor = anchor
        self.initial = initial
        self.operations = operations
        self.physicalValidation = physicalValidation
    }

    private enum CodingKeys: String, CodingKey { case schemaVersion, technique, title, anchor, initial, operations, physicalValidation }

    /// Decoding fails closed: a recipe that does not validate is never constructed.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(schemaVersion: try c.decode(Int.self, forKey: .schemaVersion),
                  technique: try c.decode(TechniqueID.self, forKey: .technique),
                  title: try c.decode(String.self, forKey: .title),
                  anchor: try c.decode(Anchor.self, forKey: .anchor),
                  initial: try c.decode(Arrangement.self, forKey: .initial),
                  operations: try c.decode([CrossingOperation].self, forKey: .operations),
                  physicalValidation: try c.decode(PhysicalValidation.self, forKey: .physicalValidation))
        try RecipeValidator.validate(self)
    }

    /// Arrangement after `completed` operations; `completed` is clamped to the recipe.
    public func arrangement(afterCompleting completed: Int) -> Arrangement {
        let n = min(max(completed, 0), operations.count)
        return n == 0 ? initial : operations[n - 1].post
    }
}
