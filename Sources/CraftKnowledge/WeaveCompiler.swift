import Foundation

public struct Crossing: Codable, Equatable, Sendable {
    public let cord: String
    public let pass: Pass
    public init(cord: String, pass: Pass) {
        self.cord = cord
        self.pass = pass
    }
}

/// One move of one cord, with the full cord order before and after so it can be checked and drawn on its own.
public struct WeaveStep: Codable, Equatable, Sendable {
    public let index: Int
    public let cord: String
    public let from: Int
    public let to: Int
    /// Every cord the moving cord crosses, in the order it meets them.
    public let crossings: [Crossing]
    public let leavesLoop: Bool
    /// The cord whose open loop this cord passes through, if any.
    public let throughLoopOf: String?
    public let tighten: Bool
    public let pre: [String]
    public let post: [String]

    public init(index: Int, cord: String, from: Int, to: Int, crossings: [Crossing], leavesLoop: Bool,
                throughLoopOf: String?, tighten: Bool, pre: [String], post: [String]) {
        self.index = index
        self.cord = cord
        self.from = from
        self.to = to
        self.crossings = crossings
        self.leavesLoop = leavesLoop
        self.throughLoopOf = throughLoopOf
        self.tighten = tighten
        self.pre = pre
        self.post = post
    }
}

/// A compiled, validated sequence for one body technique variant. Text and any future animation
/// both read these steps, so they cannot disagree.
public struct WeaveRecipe: Codable, Equatable, Sendable {
    public let entry: String
    public let entryVersion: Int
    public let variant: String
    public let repeats: Int
    public let cords: [Cord]
    public let fixedRoles: [String]
    public let steps: [WeaveStep]
    public let physicalValidation: String
    /// What one repeat is called, such as "square knot". Every repeat is the same moves.
    public let unitName: String

    /// Moves in one repeat: the only moves a learner has to be taught.
    public var stepsPerUnit: Int { steps.count / max(repeats, 1) }

    public init(entry: String, entryVersion: Int, variant: String, repeats: Int, cords: [Cord], fixedRoles: [String],
                steps: [WeaveStep], physicalValidation: String, unitName: String = "repeat") {
        self.entry = entry
        self.entryVersion = entryVersion
        self.variant = variant
        self.repeats = repeats
        self.cords = cords
        self.fixedRoles = fixedRoles
        self.steps = steps
        self.physicalValidation = physicalValidation
        self.unitName = unitName
    }

    public func label(_ cord: String) -> String { cords.first { $0.id == cord }?.label ?? cord }

    /// Plain-English instruction generated only from the step, so it names exactly what the step does.
    public func instruction(at index: Int) -> String? {
        guard steps.indices.contains(index) else { return nil }
        let step = steps[index]
        let count = step.pre.count
        let ordinals = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth"]
        let side = step.from == 0 ? "on the left" : step.from == count - 1 ? "on the right"
            : step.from < ordinals.count ? "(\(ordinals[step.from]) from the left)" : "in position \(step.from + 1)"
        var groups: [(Pass, [String])] = []
        for crossing in step.crossings {
            if let last = groups.last, last.0 == crossing.pass { groups[groups.count - 1].1.append(label(crossing.cord)) }
            else { groups.append((crossing.pass, [label(crossing.cord)])) }
        }
        let path = groups.map { "\($0.0.rawValue) \(Self.list($0.1))" }
        var sentence = "Take \(label(step.cord)) \(side) and pass it " + Self.list(path)
        if let loop = step.throughLoopOf { sentence += ", then up through the loop of \(label(loop))" }
        if step.leavesLoop { sentence += ", leaving a loop on the side it started from" }
        sentence += "."
        if step.tighten { sentence += " Pull both working ends to tighten the knot." }
        return sentence
    }

    private static func list(_ items: [String]) -> String {
        items.count <= 1 ? items.joined() : items.dropLast().joined(separator: ", ") + " and " + items.last!
    }
}

public enum WeaveError: Error, Equatable, Sendable {
    case notABodyTechnique(String)
    case unknownVariant(String)
    case repeatsOutOfRange(Int)
    case positionOutOfRange(step: Int)
    case roleMismatch(step: Int, expected: String, found: String)
    case fixedCordMoved(step: Int)
    case passCountMismatch(step: Int)
    case invalidInitialOrder
    case outOfOrder(step: Int)
    case discontinuousState(step: Int)
    case wrongCord(step: Int)
    case wrongCrossings(step: Int)
    case wrongPostState(step: Int)
    case loopNotOpen(step: Int)
    case loopsLeftOpen
}

/// Compiles knowledge into steps. It only follows the entry's motifs; it never invents a move.
public enum WeaveCompiler {
    public static func compile(_ entry: KnowledgeEntry, variant variantID: String, repeats: Int) throws -> WeaveRecipe {
        guard entry.kind == .body, let cords = entry.cords, let motifs = entry.motifs else { throw WeaveError.notABodyTechnique(entry.id) }
        guard let variant = entry.variant(variantID), let unit = variant.unit, let range = variant.repeats else {
            throw WeaveError.unknownVariant(variantID)
        }
        guard (range.min...range.max).contains(repeats) else { throw WeaveError.repeatsOutOfRange(repeats) }
        let roles = Dictionary(uniqueKeysWithValues: cords.map { ($0.id, $0.role) })

        var order = cords.map(\.id)
        var steps: [WeaveStep] = []
        for _ in 0..<repeats {
            for rule in unit.flatMap({ motifs[$0] ?? [] }) {
                let i = steps.count
                let from = rule.move.resolve(count: order.count), to = rule.to.resolve(count: order.count)
                guard order.indices.contains(from), order.indices.contains(to), from != to else { throw WeaveError.positionOutOfRange(step: i) }
                let cord = order[from]
                guard roles[cord] == rule.role else { throw WeaveError.roleMismatch(step: i, expected: rule.role, found: roles[cord] ?? "?") }
                let crossed = WeaveValidator.crossed(order, from: from, to: to)
                guard crossed.count == rule.passes.count else { throw WeaveError.passCountMismatch(step: i) }
                let post = WeaveValidator.moved(order, from: from, to: to)
                let previous = steps.last
                steps.append(WeaveStep(index: i, cord: cord, from: from, to: to,
                                       crossings: zip(crossed, rule.passes).map { Crossing(cord: $0, pass: $1) },
                                       leavesLoop: rule.leavesLoop ?? false,
                                       throughLoopOf: rule.throughLoopOfPrevious == true ? previous?.cord : nil,
                                       tighten: rule.thenTighten ?? false, pre: order, post: post))
                order = post
            }
        }
        let recipe = WeaveRecipe(entry: entry.id, entryVersion: entry.version, variant: variant.id, repeats: repeats,
                                 cords: cords, fixedRoles: entry.fixedRoles ?? [], steps: steps,
                                 physicalValidation: entry.physicalValidation, unitName: variant.unitName ?? "repeat")
        try WeaveValidator.validate(recipe)
        return recipe
    }
}

/// Checks the topology of any step sequence, whoever produced it: continuous cord order, the
/// moving cord crosses exactly the cords between its positions, fixed cords never move, and every
/// loop that is passed through was left open just before and is closed by the end.
public enum WeaveValidator {
    public static func validate(_ recipe: WeaveRecipe) throws {
        let fixed = Set(recipe.cords.filter { recipe.fixedRoles.contains($0.role) }.map(\.id))
        var order = recipe.cords.map(\.id)
        guard Set(order).count == order.count, !order.isEmpty else { throw WeaveError.invalidInitialOrder }
        var openLoops = Set<String>()
        for (i, step) in recipe.steps.enumerated() {
            guard step.index == i else { throw WeaveError.outOfOrder(step: i) }
            guard step.pre == order else { throw WeaveError.discontinuousState(step: i) }
            guard order.indices.contains(step.from), order.indices.contains(step.to), step.from != step.to else {
                throw WeaveError.positionOutOfRange(step: i)
            }
            guard order[step.from] == step.cord else { throw WeaveError.wrongCord(step: i) }
            guard !fixed.contains(step.cord) else { throw WeaveError.fixedCordMoved(step: i) }
            guard step.crossings.map(\.cord) == crossed(order, from: step.from, to: step.to) else { throw WeaveError.wrongCrossings(step: i) }
            if let loop = step.throughLoopOf {
                guard openLoops.contains(loop), i > 0, recipe.steps[i - 1].cord == loop else { throw WeaveError.loopNotOpen(step: i) }
            }
            let next = moved(order, from: step.from, to: step.to)
            guard step.post == next else { throw WeaveError.wrongPostState(step: i) }
            if step.leavesLoop { openLoops.insert(step.cord) }
            if step.tighten { openLoops.removeAll() }
            order = next
        }
        guard openLoops.isEmpty else { throw WeaveError.loopsLeftOpen }
    }

    static func crossed(_ order: [String], from: Int, to: Int) -> [String] {
        from < to ? Array(order[(from + 1)...to]) : Array(order[to..<from].reversed())
    }

    static func moved(_ order: [String], from: Int, to: Int) -> [String] {
        var next = order
        next.insert(next.remove(at: from), at: to)
        return next
    }
}
