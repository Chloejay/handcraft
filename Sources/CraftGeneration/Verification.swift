import Foundation
import CraftKnowledge

/// What a reviewer saw in a generated clip. Every property is optional: nil means not observed.
/// `source` is "human:<name>" for a person checking against the real knot, or "model:<name>"
/// for a multimodal model, whose judgement is never treated as proof.
public struct ClipObservation: Codable, Equatable, Sendable {
    public let source: String
    public let strandCount: Int?
    public let colours: [String: String]?
    /// Pairs [top, bottom] seen crossing.
    public let crossings: [[String]]?
    /// Pairs [mover, loop owner] seen threading.
    public let threaded: [[String]]?
    public let coresMoved: Bool?
    public let finalOrder: [String]?
    /// Temporal problems, such as "strand R disappears at 3.1 s".
    public let discontinuities: [String]

    public init(source: String, strandCount: Int? = nil, colours: [String: String]? = nil, crossings: [[String]]? = nil, threaded: [[String]]? = nil,
                coresMoved: Bool? = nil, finalOrder: [String]? = nil, discontinuities: [String] = []) {
        self.source = source; self.strandCount = strandCount; self.colours = colours; self.crossings = crossings; self.threaded = threaded
        self.coresMoved = coresMoved; self.finalOrder = finalOrder; self.discontinuities = discontinuities
    }
}

public struct Finding: Equatable, Sendable {
    public enum Status: String, Sendable {
        /// Matches, and the observer is a person checking against a real demonstration.
        case verified
        /// Matches, but only a model said so.
        case consistentByModel
        case inconsistent
        /// Not observed, or observed both ways.
        case ambiguous
        /// No camera can establish this property.
        case unverifiable
    }
    public let operation: String
    public let requirement: Requirement
    public let status: Status
    public init(operation: String, requirement: Requirement, status: Status) { self.operation = operation; self.requirement = requirement; self.status = status }
}

public enum ClipVerifier {
    public static func verify(_ ops: [ProceduralOperation], against obs: ClipObservation) -> [Finding] {
        let human = obs.source.hasPrefix("human:")
        let match: Finding.Status = human ? .verified : .consistentByModel
        var findings: [Finding] = []
        var seen = Set<Requirement>()
        for op in ops {
            for r in op.requirements where seen.insert(r).inserted {
                let status: Finding.Status
                switch r.kind {
                case .unverifiable: status = .unverifiable
                case .strandCount: status = obs.strandCount.map { $0 == r.strands.count ? match : .inconsistent } ?? .ambiguous
                case .strandColour: status = obs.colours?[r.strands[0]].map { $0 == r.detail ? match : .inconsistent } ?? .ambiguous
                case .crossing, .loopThreaded:
                    let pairs = (r.kind == .crossing ? obs.crossings : obs.threaded) ?? []
                    let right = pairs.contains(r.strands), wrong = pairs.contains(r.strands.reversed())
                    status = right && !wrong ? match : wrong && !right ? .inconsistent : .ambiguous
                case .coresStationary: status = obs.coresMoved.map { $0 ? .inconsistent : match } ?? .ambiguous
                case .finalOrder: status = obs.finalOrder.map { $0 == r.strands ? match : .inconsistent } ?? .ambiguous
                }
                findings.append(Finding(operation: op.id, requirement: r, status: status))
            }
        }
        for d in obs.discontinuities {
            findings.append(Finding(operation: ops.first?.id ?? "", requirement: Requirement(kind: .unverifiable, strands: [], detail: "temporal: \(d)"),
                                    status: .inconsistent))
        }
        return findings
    }
}

public struct Budget: Equatable, Sendable {
    public let maxAttempts: Int
    public let maxUSD: Double
    public var attempts: Int
    public var spentUSD: Double
    public init(maxAttempts: Int, maxUSD: Double, attempts: Int = 0, spentUSD: Double = 0) {
        self.maxAttempts = maxAttempts; self.maxUSD = maxUSD; self.attempts = attempts; self.spentUSD = spentUSD
    }
}

public enum RecoveryDecision: Equatable, Sendable {
    /// Accepted; `experimental` unless every checkable requirement was verified by a person.
    case accept(experimental: Bool)
    case switchStrategy(Strategy, reason: String)
    case split(operations: [String], reason: String)
    case regenerate(operations: [String], reason: String)
    case requestReview(reason: String)
    case useVerifiedClipOrDemonstration(reason: String)
}

/// Chooses the next step from evidence. The procedure was validated against the recipe before
/// generation, so a crossing the clip gets wrong is a synthesis failure, not a craft failure.
public enum RecoveryPlanner {
    public static func decide(_ findings: [Finding], ops: [ProceduralOperation], used strategy: Strategy,
                              capabilities: ProviderCapabilities, budget: Budget, clipSeconds: Double) -> RecoveryDecision {
        let wrong = findings.filter { $0.status == .inconsistent }
        let unclear = findings.filter { $0.status == .ambiguous }
        if wrong.isEmpty && unclear.isEmpty {
            let allHuman = findings.allSatisfy { $0.status == .verified || $0.status == .unverifiable }
            return .accept(experimental: !allHuman)
        }
        if wrong.isEmpty { return .requestReview(reason: "\(unclear.count) requirements were not observed; a person must check them against a real knot.") }
        let nextCost = (capabilities.usdPerSecond ?? 0) * clipSeconds
        guard budget.attempts < budget.maxAttempts, budget.spentUSD + nextCost <= budget.maxUSD else {
            return .useVerifiedClipOrDemonstration(reason: "Budget spent after \(budget.attempts) attempts; generation is not converging on the correct crossings.")
        }
        let failedOps = Array(Set(wrong.map(\.operation))).sorted()
        let topology = wrong.contains { [.crossing, .loopThreaded, .finalOrder].contains($0.requirement.kind) }
        if topology, strategy != .referenceVideo, strategy != .motionGuided, capabilities.strategies.contains(.referenceVideo) {
            return .switchStrategy(.referenceVideo, reason: "Wrong crossings from \(strategy.rawValue); a verified reference motion constrains topology better than words.")
        }
        if topology, ops.count > 2 {
            return .split(operations: failedOps, reason: "Too many crossings in one clip; generate the failing operations on their own.")
        }
        return .regenerate(operations: failedOps, reason: "Appearance or continuity problem; regenerate only the failing segment.")
    }
}
