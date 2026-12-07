import Foundation

// Procedural operations: what a person's hands actually do, derived from a validated
// `WeaveRecipe`. A recipe step records topology (which cord moves, which cords it crosses);
// an operation splits it into the separate actions a demonstration must show, such as
// "cross in front of the cores" and "thread up through the loop", with the hand that acts,
// grasp and release events, what must be true before and after, and what a video must show
// to count as correct. Nothing here depends on how the action is rendered or generated.

public enum Hand: String, Codable, Sendable { case left, right, both }

public enum Action: String, Codable, Sendable {
    /// Lay out the cords in their starting order, cores held still.
    case establish
    /// Carry a working end across the front of the cords it passes over.
    case crossFront
    /// Lay another working end over the end that has just crossed.
    case passOver
    /// Carry a working end behind the cords it passes under.
    case crossBehind
    /// Bring a working end forward through an open loop.
    case threadThroughLoop
    /// Pull the working ends apart so the knot closes on the cores.
    case tighten
}

public struct HandEvent: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case grasp, release }
    public let hand: Hand
    public let kind: Kind
    public let strand: String
}

/// What a video of this operation must show. `Kind.unverifiable` records properties no
/// camera can establish (tension, for instance) so they are never reported as checked.
public struct Requirement: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case strandCount, strandColour, crossing, loopThreaded, coresStationary, finalOrder, unverifiable
    }
    public let kind: Kind
    public let strands: [String]
    public let detail: String
    public init(kind: Kind, strands: [String], detail: String) { self.kind = kind; self.strands = strands; self.detail = detail }
}

public enum Recovery: String, Codable, Sendable {
    case regenerateSegment, splitOperation, addReferenceVideo, improveReferenceImages, useVerifiedClip, requestDemonstration
}

public struct ProceduralOperation: Codable, Equatable, Sendable {
    public let id: String
    public let technique: String
    public let action: Action
    public let activeStrands: [String]
    public let hands: [HandEvent]
    /// Crossings created by this operation; `cord` is crossed by the first active strand.
    public let crossings: [Crossing]
    public let throughLoopOf: String?
    public let leavesLoop: Bool
    public let pre: [String]
    public let post: [String]
    /// Steps of the recipe this operation realises; consecutive operations may share one.
    public let recipeStep: Int?
    public let requirements: [Requirement]
    public let recovery: [Recovery]

    public init(id: String, technique: String, action: Action, activeStrands: [String], hands: [HandEvent], crossings: [Crossing],
                throughLoopOf: String?, leavesLoop: Bool, pre: [String], post: [String], recipeStep: Int?,
                requirements: [Requirement], recovery: [Recovery]) {
        self.id = id; self.technique = technique; self.action = action; self.activeStrands = activeStrands; self.hands = hands
        self.crossings = crossings; self.throughLoopOf = throughLoopOf; self.leavesLoop = leavesLoop; self.pre = pre; self.post = post
        self.recipeStep = recipeStep; self.requirements = requirements; self.recovery = recovery
    }
}

public enum ProcedureError: Error, Equatable, Sendable {
    case crossingsDoNotMatchRecipe(step: Int)
    case discontinuous(operation: String)
}

public enum ProcedureCompiler {
    /// Splits the first repeat of `recipe` (the only unique moves) into hand operations.
    /// `colours` maps cords to colour names for the colour requirements; it may be empty.
    public static func operations(for recipe: WeaveRecipe, colours: [String: String] = [:]) throws -> [ProceduralOperation] {
        let roles = Dictionary(uniqueKeysWithValues: recipe.cords.map { ($0.id, $0.role) })
        let fixed = Set(recipe.cords.filter { recipe.fixedRoles.contains($0.role) }.map(\.id))
        let initial = recipe.cords.map(\.id)
        func hand(_ cord: String, in order: [String]) -> Hand { (order.firstIndex(of: cord) ?? 0) < order.count / 2 ? .left : .right }
        func grip(_ h: Hand, _ cord: String) -> [HandEvent] { [HandEvent(hand: h, kind: .grasp, strand: cord), HandEvent(hand: h, kind: .release, strand: cord)] }
        let base: [Requirement] = [Requirement(kind: .strandCount, strands: initial, detail: "\(initial.count) strands visible throughout")]
            + initial.compactMap { c in colours[c].map { Requirement(kind: .strandColour, strands: [c], detail: $0) } }
            + (fixed.isEmpty ? [] : [Requirement(kind: .coresStationary, strands: fixed.sorted(), detail: "core strands do not move")])

        var ops: [ProceduralOperation] = []
        func add(_ action: Action, _ active: [String], hands: [HandEvent], crossings: [Crossing] = [], through: String? = nil,
                 loop: Bool = false, pre: [String], post: [String], step: Int?, extra: [Requirement] = [], recovery: [Recovery]) {
            ops.append(ProceduralOperation(id: "\(recipe.entry).\(ops.count + 1)", technique: "\(recipe.entry)@\(recipe.entryVersion)/\(recipe.variant)",
                                           action: action, activeStrands: active, hands: hands, crossings: crossings, throughLoopOf: through,
                                           leavesLoop: loop, pre: pre, post: post, recipeStep: step, requirements: base + extra, recovery: recovery))
        }
        func crossingRequirements(_ mover: String, _ crossings: [Crossing]) -> [Requirement] {
            crossings.map { c in
                let (top, bottom) = c.pass == .over ? (mover, c.cord) : (c.cord, mover)
                return Requirement(kind: .crossing, strands: [top, bottom], detail: "\(top) lies over \(bottom)")
            }
        }

        add(.establish, initial, hands: [], pre: initial, post: initial, step: nil,
            extra: [Requirement(kind: .finalOrder, strands: initial, detail: initial.joined(separator: " "))], recovery: [.improveReferenceImages])
        for step in recipe.steps.prefix(recipe.stepsPerUnit) {
            let h = hand(step.cord, in: step.pre)
            let over = step.crossings.filter { $0.pass == .over }, under = step.crossings.filter { $0.pass == .under }
            if step.leavesLoop {
                // The mover crosses in front, leaving a loop; each cord it goes under is then laid over its end.
                add(.crossFront, [step.cord], hands: grip(h, step.cord), crossings: over, loop: true, pre: step.pre,
                    post: under.isEmpty ? step.post : step.pre, step: step.index,
                    extra: crossingRequirements(step.cord, over), recovery: [.regenerateSegment, .addReferenceVideo])
                for (n, c) in under.enumerated() {
                    let other = hand(c.cord, in: step.pre)
                    add(.passOver, [c.cord, step.cord], hands: grip(other, c.cord), crossings: [Crossing(cord: step.cord, pass: .over)],
                        pre: n == 0 ? step.pre : step.post, post: step.post, step: step.index,
                        extra: crossingRequirements(c.cord, [Crossing(cord: step.cord, pass: .over)]), recovery: [.regenerateSegment, .splitOperation])
                }
            } else if let loop = step.throughLoopOf {
                add(.crossBehind, [step.cord], hands: grip(h, step.cord), crossings: under, pre: step.pre, post: step.pre, step: step.index,
                    extra: crossingRequirements(step.cord, under), recovery: [.regenerateSegment, .addReferenceVideo])
                add(.threadThroughLoop, [step.cord, loop], hands: grip(h, step.cord), through: loop, pre: step.pre, post: step.post, step: step.index,
                    extra: [Requirement(kind: .loopThreaded, strands: [step.cord, loop], detail: "\(step.cord) comes up through the loop of \(loop)")],
                    recovery: [.splitOperation, .useVerifiedClip])
            } else {
                add(.crossFront, [step.cord], hands: grip(h, step.cord), crossings: step.crossings, pre: step.pre, post: step.post, step: step.index,
                    extra: crossingRequirements(step.cord, step.crossings), recovery: [.regenerateSegment])
            }
            if step.tighten {
                let working = step.post.filter { roles[$0] != nil && !fixed.contains($0) }
                add(.tighten, working, hands: working.flatMap { grip(hand($0, in: step.post), $0) }, pre: step.post, post: step.post, step: step.index,
                    extra: [Requirement(kind: .finalOrder, strands: step.post, detail: step.post.joined(separator: " ")),
                            Requirement(kind: .unverifiable, strands: working, detail: "knot tension and evenness")],
                    recovery: [.regenerateSegment, .requestDemonstration])
            }
        }
        try validate(ops, against: recipe)
        return ops
    }

    /// The operations must realise exactly the recipe's crossings, in order, with continuous state.
    public static func validate(_ ops: [ProceduralOperation], against recipe: WeaveRecipe) throws {
        var state = recipe.cords.map(\.id)
        for op in ops {
            guard op.pre == state else { throw ProcedureError.discontinuous(operation: op.id) }
            state = op.post
        }
        for step in recipe.steps.prefix(recipe.stepsPerUnit) {
            var shown = Set<String>()
            for op in ops where op.recipeStep == step.index {
                for c in op.crossings {
                    let pair = op.activeStrands[0] == step.cord ? "\(c.cord):\(c.pass.rawValue)"
                        : "\(op.activeStrands[0]):\(c.pass == .over ? Pass.under.rawValue : Pass.over.rawValue)"
                    shown.insert(pair)
                }
            }
            let expected = Set(step.crossings.map { "\($0.cord):\($0.pass.rawValue)" })
            guard shown == expected else { throw ProcedureError.crossingsDoNotMatchRecipe(step: step.index) }
        }
    }
}
