import Foundation
import CraftKnowledge

// The domain harness: perceive, then reason (cognition), then judge that reasoning
// (metacognition), and only then act. Every conclusion is traced to knowledge and observed
// features, and the agent returns its limitations instead of inventing steps it does not know.

public struct Hypothesis: Equatable, Sendable {
    public let entry: String
    public let variant: String
    public let kind: PartKind
    public let region: Region
    /// Expected features found minus excluded features found, scaled to the number expected.
    public let score: Double
    public let supporting: [String]
    public let missing: [String]
    public let contradicting: [String]
}

public enum Decision: String, Equatable, Sendable {
    /// Every part is known, validated and renderable.
    case proceed
    /// The plan can be built, but the agent states what it does not know or cannot do.
    case proceedWithLimitations
    /// Two explanations fit the body equally well; the user must choose.
    case askUser
    /// No knowledge explains the body, so there is nothing truthful to teach.
    case decline
}

public struct Assessment: Equatable, Sendable {
    public var decision: Decision
    /// The weakest score among the parts the plan relies on.
    public var confidence: Double
    public var assumptions: [String] = []
    public var limitations: [String] = []
    public var questions: [String] = []
}

public enum PlanStep: Equatable, Sendable {
    case gather(parts: [String])
    case manual(entry: String, variant: String, title: String, steps: [String])
    case weave(title: String, recipe: WeaveRecipe)
    /// A part the agent recognised but has no method for.
    case unsupported(entry: String, title: String)
}

public struct TraceLine: Equatable, Sendable {
    public enum Stage: String, Sendable { case perceive, cognition, metacognition, action }
    public let stage: Stage
    public let text: String
}

public struct AgentResult: Sendable {
    public let trace: [TraceLine]
    public let hypotheses: [Hypothesis]
    public let assessment: Assessment
    /// Present only when the decision allows acting.
    public let plan: [PlanStep]?
    public let safety: [String]
    /// Colour of each body cord, taken from the photo; empty when none could be assigned.
    public var cordColours: [String: RGB] = [:]
}

/// What the agent can do besides reasoning. It must not plan an action it has no tool for.
public struct Capabilities: Sendable {
    /// Body techniques the animation renderer can turn into a guide video.
    public var animates: Set<String>
    public init(animates: Set<String> = []) { self.animates = animates }
}

public struct CraftAgent: Sendable {
    public let knowledge: KnowledgeBase
    public let capabilities: Capabilities
    public static let acceptScore = 0.6
    public static let ambiguityMargin = 0.15

    public init(knowledge: KnowledgeBase, capabilities: Capabilities = Capabilities()) {
        self.knowledge = knowledge
        self.capabilities = capabilities
    }

    public func run(_ observation: Observation) -> AgentResult {
        var trace: [TraceLine] = []
        func note(_ stage: TraceLine.Stage, _ text: String) { trace.append(TraceLine(stage: stage, text: text)) }

        // Perceive: keep only features the knowledge can reason about.
        let vocabulary = knowledge.featureIDs
        let unknown = observation.features.filter { !vocabulary.contains($0.feature) }.map(\.feature)
        let features = observation.features.filter { vocabulary.contains($0.feature) }
        note(.perceive, "\(features.count) known features from \(observation.source.rawValue) observation; colours: \(observation.colours.joined(separator: ", ")).")
        if !unknown.isEmpty { note(.perceive, "Ignored features outside the vocabulary: \(unknown.joined(separator: ", ")).") }

        // Cognition: decompose by region, then rank every knowledge variant that could make each part.
        var all: [Hypothesis] = []
        var chosen: [Hypothesis] = []
        var bodyAmbiguous: [Hypothesis] = []
        for region in Region.allCases {
            let seen = Dictionary(features.filter { $0.region == region }.map { ($0.feature, min(max($0.confidence, 0), 1)) },
                                  uniquingKeysWith: max)
            let candidates = knowledge.entries.filter { region.kinds.contains($0.kind.rawValue) }.flatMap { entry in
                entry.variants.map { Self.score(entry, $0, region: region, seen: seen) }
            }
            all += candidates.sorted { $0.score > $1.score }
            // Hypotheses compete only when they rest on the same evidence (or both claim to be the body);
            // parts with separate evidence, such as a wrap and a tassel, are both accepted.
            var accepted: [Hypothesis] = []
            for candidate in candidates.sorted(by: { $0.score > $1.score }) where candidate.score >= Self.acceptScore {
                let rival = accepted.first { a in
                    a.kind == candidate.kind && (a.kind == .body || !Set(a.supporting).isDisjoint(with: candidate.supporting))
                }
                guard let rival else { accepted.append(candidate); continue }
                if rival.kind == .body, rival.score - candidate.score < Self.ambiguityMargin, bodyAmbiguous.isEmpty {
                    bodyAmbiguous = [rival, candidate]
                }
            }
            for best in accepted {
                let runnerUp = candidates.filter { $0.kind == best.kind && $0 != best && !Set($0.supporting).isDisjoint(with: best.supporting) }
                    .max { $0.score < $1.score }
                note(.cognition, "\(region.rawValue) \(best.kind.rawValue): \(best.entry)/\(best.variant) scores \(Self.fmt(best.score))"
                     + " (supports: \(best.supporting.joined(separator: ", ")))"
                     + (best.missing.isEmpty ? "" : "; missing: \(best.missing.joined(separator: ", "))")
                     + (runnerUp.map { "; next best \($0.entry)/\($0.variant) at \(Self.fmt($0.score))" } ?? "") + ".")
            }
            if region == .body, accepted.isEmpty, let closest = candidates.max(by: { $0.score < $1.score }) {
                note(.cognition, "Body: no technique fits; closest is \(closest.entry)/\(closest.variant) at \(Self.fmt(closest.score)).")
            }
            chosen += accepted
        }

        // Metacognition: how sure am I, what did I not explain, what do I not know, what can I not do?
        var assessment = Assessment(decision: .proceed, confidence: chosen.map(\.score).min() ?? 0)
        let explained = Set(chosen.flatMap { h in h.supporting.map { "\(h.region.rawValue):\($0)" } })
        let unexplained = features.filter { $0.confidence >= 0.5 && !explained.contains("\($0.region.rawValue):\($0.feature)") }
        for f in unexplained {
            assessment.limitations.append("Observed \(f.feature) in the \(f.region.rawValue) is not explained by the chosen knowledge; the result may differ from the image there.")
        }
        if !unknown.isEmpty { assessment.limitations.append("Some observed features are outside the vocabulary and were not used.") }
        if !observation.provenanceVerified {
            assessment.limitations.append("The image is not confirmed to show a real, physically made piece, so it is not evidence that the design works or of how much material it uses.")
        }
        guard let body = chosen.first(where: { $0.kind == .body }), let bodyEntry = knowledge.entry(body.entry) else {
            assessment.decision = .decline
            note(.metacognition, "No body technique in my knowledge explains this piece. Declining instead of inventing steps.")
            return AgentResult(trace: trace, hypotheses: all, assessment: assessment, plan: nil, safety: [])
        }
        if !bodyAmbiguous.isEmpty {
            assessment.decision = .askUser
            assessment.questions.append("Is the body \(bodyAmbiguous.map { "\($0.entry)/\($0.variant)" }.joined(separator: " or "))?")
            note(.metacognition, "Body is ambiguous between \(bodyAmbiguous.map(\.variant).joined(separator: " and ")); asking before acting.")
            return AgentResult(trace: trace, hypotheses: all, assessment: assessment, plan: nil, safety: [])
        }
        let variant = bodyEntry.variant(body.variant)!
        let range = variant.repeats!
        var repeats = range.min
        if let estimate = observation.repeatUnits {
            repeats = min(max(estimate.value, range.min), range.max)
            if repeats != estimate.value { assessment.limitations.append("Observed \(estimate.value) repeats is outside the supported \(range.min)–\(range.max); using \(repeats).") }
            if estimate.confidence < 0.7 { assessment.assumptions.append("About \(repeats) repeats of the \(variant.unitName ?? "unit") counted from the image (confidence \(Self.fmt(estimate.confidence))); change the length if yours differs.") }
        } else {
            assessment.assumptions.append("Length not observed; starting with \(repeats) \(variant.unitName ?? "units").")
        }
        // Colours: map the photo's palette onto cords with the knowledge's conventional layouts.
        let palette = observation.colours.compactMap(RGB.init(hex:))
        var cordColours: [String: RGB] = [:]
        if let layouts = bodyEntry.colourLayouts, !layouts.isEmpty, !palette.isEmpty {
            let used = min(palette.count, layouts.count)
            cordColours = layouts[used - 1].mapValues { palette[$0] }
            let described = (bodyEntry.cords ?? []).map { "\($0.label) \(cordColours[$0.id]!.hex)" }.joined(separator: ", ")
            assessment.assumptions.append("Colours from the photo: \(described). \(bodyEntry.colourNote ?? "") Swap them if your piece is set up differently.")
            if palette.count > used { assessment.limitations.append("The photo has \(palette.count) main colours; this technique's known layouts use at most \(used), so the rest (often leather or metal) are ignored.") }
            note(.cognition, "Assigned photo colours to cords: \(described).")
        } else {
            assessment.questions.append("Which colour is each cord? No colours were found in the photo.")
        }
        let parts = chosen.compactMap { knowledge.entry($0.entry) }
        for entry in parts {
            if entry.physicalValidation != "reviewed" { assessment.limitations.append("\(entry.name): not yet made and reviewed with real material.") }
            if entry.kind != .body, entry.variants.allSatisfy({ $0.procedure == nil }) {
                assessment.limitations.append("\(entry.name): recognised, but I have no method to teach it.")
            }
            if let material = entry.material, material.status != .measured { assessment.limitations.append("\(entry.name) material: \(material.note)") }
        }
        if !capabilities.animates.contains(bodyEntry.id) {
            assessment.limitations.append("No animation renderer exists for \(bodyEntry.name) yet, so I can produce the validated step sequence but not the video.")
        }
        assessment.decision = assessment.limitations.isEmpty ? .proceed : .proceedWithLimitations
        note(.metacognition, "Decision: \(assessment.decision.rawValue), weakest confidence \(Self.fmt(assessment.confidence)); \(assessment.limitations.count) limitations, \(assessment.questions.count) open questions.")

        // Action: compile through the validator; a failure stops the plan rather than being patched.
        let recipe: WeaveRecipe
        do { recipe = try WeaveCompiler.compile(bodyEntry, variant: variant.id, repeats: repeats) } catch {
            assessment.decision = .decline
            assessment.limitations.append("The body sequence failed validation: \(error).")
            note(.action, "Compilation failed closed: \(error).")
            return AgentResult(trace: trace, hypotheses: all, assessment: assessment, plan: nil, safety: [])
        }
        note(.action, "Compiled \(bodyEntry.id)/\(variant.id) × \(repeats): \(recipe.steps.count) validated moves.")
        var plan: [PlanStep] = [.gather(parts: parts.flatMap { $0.parts ?? [] })]
        for region in Region.allCases {
            for entry in Self.ordered(parts.filter { region.kinds.contains($0.kind.rawValue) }) {
                let h = chosen.first { $0.entry == entry.id }!
                if entry.kind == .body { plan.append(.weave(title: variant.name, recipe: recipe)) }
                else if let steps = entry.variant(h.variant)?.procedure { plan.append(.manual(entry: entry.id, variant: h.variant, title: entry.name, steps: steps)) }
                else { plan.append(.unsupported(entry: entry.id, title: entry.name)) }
            }
        }
        note(.action, "Plan has \(plan.count) steps.")
        return AgentResult(trace: trace, hypotheses: all, assessment: assessment, plan: plan,
                           safety: Array(Set(parts.flatMap(\.safety))).sorted(), cordColours: cordColours)
    }

    /// Features the knowledge uses to tell parts apart in a region, so perception (a person or a
    /// model) is asked only about what can change the agent's reasoning.
    public func features(for region: Region) -> [Feature] {
        let used = Set(knowledge.entries.filter { region.kinds.contains($0.kind.rawValue) }
            .flatMap { $0.variants.flatMap { $0.signature.expects + $0.signature.excludes } })
        return knowledge.features.filter { used.contains($0.id) }
    }

    static func score(_ entry: KnowledgeEntry, _ variant: Variant, region: Region, seen: [String: Double]) -> Hypothesis {
        let expects = variant.signature.expects, excludes = variant.signature.excludes
        let found = expects.reduce(0) { $0 + (seen[$1] ?? 0) }
        let against = excludes.reduce(0) { $0 + (seen[$1] ?? 0) }
        return Hypothesis(entry: entry.id, variant: variant.id, kind: entry.kind, region: region,
                          score: expects.isEmpty ? 0 : (found - against) / Double(expects.count),
                          supporting: expects.filter { seen[$0] != nil }, missing: expects.filter { seen[$0] == nil },
                          contradicting: excludes.filter { seen[$0] != nil })
    }

    /// Orders entries so each comes after the entries it names in `after`; otherwise keeps kind order.
    static func ordered(_ entries: [KnowledgeEntry]) -> [KnowledgeEntry] {
        let kindOrder: [PartKind] = [.hardware, .attachment, .cover, .body, .finish]
        var remaining = entries.sorted { kindOrder.firstIndex(of: $0.kind)! < kindOrder.firstIndex(of: $1.kind)! }
        var result: [KnowledgeEntry] = []
        while let next = remaining.firstIndex(where: { e in (e.after ?? []).allSatisfy { dep in !remaining.contains { $0.id == dep } } }) {
            result.append(remaining.remove(at: next))
        }
        return result + remaining
    }

    static func fmt(_ value: Double) -> String { String(format: "%.2f", value) }
}

extension AgentResult {
    /// A readable account of the run: reasoning trace, assessment and plan.
    public var report: String {
        var lines = trace.map { "[\($0.stage.rawValue)] \($0.text)" }
        lines.append("")
        lines.append("Decision: \(assessment.decision.rawValue) (confidence \(CraftAgent.fmt(assessment.confidence)))")
        for (title, items) in [("Assumptions", assessment.assumptions), ("Limitations", assessment.limitations), ("Questions", assessment.questions), ("Safety", safety)] where !items.isEmpty {
            lines.append("\(title):")
            lines += items.map { "  - \($0)" }
        }
        guard let plan else { return lines.joined(separator: "\n") }
        lines.append("Plan:")
        for (n, step) in plan.enumerated() {
            switch step {
            case .gather(let parts): lines.append("\(n + 1). Gather: \(parts.joined(separator: ", "))")
            case .manual(_, _, let title, let steps):
                lines.append("\(n + 1). \(title)")
                lines += steps.map { "     • \($0)" }
            case .weave(let title, let recipe):
                lines.append("\(n + 1). \(title) × \(recipe.repeats) — \(recipe.steps.count) validated moves; the first are:")
                lines += (0..<min(4, recipe.steps.count)).compactMap { recipe.instruction(at: $0).map { "     • \($0)" } }
            case .unsupported(_, let title): lines.append("\(n + 1). \(title) — recognised, no method in knowledge; skipped")
            }
        }
        return lines.joined(separator: "\n")
    }
}
