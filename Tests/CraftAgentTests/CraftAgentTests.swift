import XCTest
import ImageIO
import CraftCore
import CraftVideo
import CraftGeneration
import CraftKnowledge
import CraftAgent

final class KnowledgeTests: XCTestCase {
    private let kb = try! KnowledgeBase.bundled()

    /// Edits an entry through its JSON form, as a wrong knowledge file would be written.
    private func mutated(_ id: String, _ change: (inout [String: Any]) -> Void) throws -> KnowledgeEntry {
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(kb.entry(id)!)) as! [String: Any]
        change(&object)
        return try JSONDecoder().decode(KnowledgeEntry.self, from: JSONSerialization.data(withJSONObject: object))
    }

    func testFlatBraidKnowledgeMatchesDedicatedCompiler() throws {
        for repeats in [1, 3, 12] {
            let generic = try WeaveCompiler.compile(kb.entry("flat-braid-3")!, variant: "flat", repeats: repeats)
            let dedicated = try FlatBraidCompiler.compile(FlatBraidParameters(crossings: repeats * 2))
            XCTAssertEqual(generic.steps.count, dedicated.operations.count)
            for (g, d) in zip(generic.steps, dedicated.operations) {
                XCTAssertEqual(g.cord, d.over.label)
                XCTAssertEqual(g.crossings, [Crossing(cord: d.under.label, pass: .over)])
                XCTAssertEqual(g.post, d.post.strands.map(\.label))
            }
        }
    }

    func testCobraSquareKnotByHand() throws {
        let r = try WeaveCompiler.compile(kb.entry("cobra-weave")!, variant: "cobra", repeats: 2)
        XCTAssertEqual(r.steps.map(\.post), [["C1", "C2", "R", "L"], ["R", "C1", "C2", "L"], ["L", "R", "C1", "C2"], ["L", "C1", "C2", "R"],
                                             ["C1", "C2", "R", "L"], ["R", "C1", "C2", "L"], ["L", "R", "C1", "C2"], ["L", "C1", "C2", "R"]])
        XCTAssertEqual(r.steps[0].crossings, [Crossing(cord: "C1", pass: .over), Crossing(cord: "C2", pass: .over), Crossing(cord: "R", pass: .under)])
        XCTAssertEqual(r.steps[1].crossings, [Crossing(cord: "C2", pass: .under), Crossing(cord: "C1", pass: .under)])
        XCTAssertEqual(r.steps[1].throughLoopOf, "L")
        XCTAssertEqual(r.steps[2].crossings, [Crossing(cord: "C2", pass: .over), Crossing(cord: "C1", pass: .over), Crossing(cord: "R", pass: .under)])
        XCTAssertEqual(r.steps[3].throughLoopOf, "L")
        XCTAssertEqual(Set(r.steps.map(\.cord)), ["L", "R"], "core strands never move")
        XCTAssertEqual(r.instruction(at: 0), "Take working end L on the left and pass it over core strand 1 and core strand 2 and under working end R, leaving a loop on the side it started from.")
        XCTAssertEqual(r.instruction(at: 1), "Take working end R (third from the left) and pass it under core strand 2 and core strand 1, then up through the loop of working end L. Pull both working ends to tighten the knot.")

        // Repeating only the left half knot swaps the working ends every knot: the spiral.
        let spiral = try WeaveCompiler.compile(kb.entry("cobra-weave")!, variant: "spiral", repeats: 2)
        XCTAssertEqual(spiral.steps.map(\.post).last, ["L", "C1", "C2", "R"])
        XCTAssertEqual(spiral.steps[2].cord, "R")
    }

    func testMalformedSequencesRejected() throws {
        let good = try WeaveCompiler.compile(kb.entry("cobra-weave")!, variant: "cobra", repeats: 1)
        func check(_ expected: WeaveError, _ edit: (inout [WeaveStep]) -> Void) {
            var steps = good.steps
            edit(&steps)
            let recipe = WeaveRecipe(entry: good.entry, entryVersion: good.entryVersion, variant: good.variant, repeats: 1, cords: good.cords,
                                     fixedRoles: good.fixedRoles, steps: steps, physicalValidation: good.physicalValidation)
            XCTAssertThrowsError(try WeaveValidator.validate(recipe)) { XCTAssertEqual($0 as? WeaveError, expected) }
        }
        func step(_ s: WeaveStep, cord: String? = nil, from: Int? = nil, to: Int? = nil, crossings: [Crossing]? = nil,
                  leavesLoop: Bool? = nil, through: String?? = nil, tighten: Bool? = nil, post: [String]? = nil) -> WeaveStep {
            WeaveStep(index: s.index, cord: cord ?? s.cord, from: from ?? s.from, to: to ?? s.to, crossings: crossings ?? s.crossings,
                      leavesLoop: leavesLoop ?? s.leavesLoop, throughLoopOf: through ?? s.throughLoopOf, tighten: tighten ?? s.tighten,
                      pre: s.pre, post: post ?? s.post)
        }
        check(.wrongCrossings(step: 0)) { $0[0] = step($0[0], crossings: [Crossing(cord: "C2", pass: .over), Crossing(cord: "C1", pass: .over), Crossing(cord: "R", pass: .under)]) }
        check(.loopNotOpen(step: 1)) { $0[1] = step($0[1], through: "R") }
        check(.loopNotOpen(step: 1)) { $0[0] = step($0[0], leavesLoop: false) }
        check(.loopsLeftOpen) { $0[3] = step($0[3], tighten: false) }
        check(.wrongPostState(step: 0)) { $0[0] = step($0[0], post: ["C2", "C1", "R", "L"]) }
        // Skipping the second move: the third starts from an order the cords are not in.
        check(.discontinuousState(step: 1)) { s in let t = s[2]; s[1] = WeaveStep(index: 1, cord: t.cord, from: t.from, to: t.to, crossings: t.crossings, leavesLoop: t.leavesLoop, throughLoopOf: t.throughLoopOf, tighten: t.tighten, pre: t.pre, post: t.post) }
        check(.fixedCordMoved(step: 0)) { $0[0] = WeaveStep(index: 0, cord: "C1", from: 1, to: 0, crossings: [Crossing(cord: "L", pass: .over)], leavesLoop: false, throughLoopOf: nil, tighten: false, pre: ["L", "C1", "C2", "R"], post: ["C1", "L", "C2", "R"]) }
    }

    func testMalformedKnowledgeRejected() throws {
        let features = kb.features
        func rejects(_ entry: KnowledgeEntry, _ expected: (KnowledgeError) -> Bool) {
            XCTAssertThrowsError(try KnowledgeBase(features: features, entries: [entry])) { XCTAssertTrue(expected($0 as! KnowledgeError), "\($0)") }
        }
        rejects(try mutated("cobra-weave") { o in
            var v = o["variants"] as! [[String: Any]]; var s = v[0]["signature"] as! [String: Any]
            s["expects"] = ["looks-nice"]; v[0]["signature"] = s; o["variants"] = v
        }) { $0 == .unknownFeature(entry: "cobra-weave", feature: "looks-nice") }
        // A half knot that forgets to pass under the other working end crosses the wrong number of cords.
        rejects(try mutated("cobra-weave") { o in
            var m = o["motifs"] as! [String: Any]; var h = m["half-knot-left"] as! [[String: Any]]
            h[0]["passes"] = ["over", "over"]; m["half-knot-left"] = h; o["motifs"] = m
        }) { if case .variantFailsToCompile(_, "cobra", let e) = $0 { return e.contains("passCountMismatch") } else { return false } }
        // Selecting a core strand where the knowledge says a working end must move is caught.
        rejects(try mutated("cobra-weave") { o in
            var m = o["motifs"] as! [String: Any]; var h = m["half-knot-left"] as! [[String: Any]]
            h[1]["move"] = ["index": 1]; m["half-knot-left"] = h; o["motifs"] = m
        }) { if case .variantFailsToCompile(_, _, let e) = $0 { return e.contains("roleMismatch") } else { return false } }
        rejects(try mutated("cobra-weave") { o in
            var v = o["variants"] as! [[String: Any]]; v[0]["unit"] = ["half-knot-up"]; o["variants"] = v
        }) { $0 == .unknownMotif(entry: "cobra-weave", motif: "half-knot-up") }
    }
}

final class ProcedureTests: XCTestCase {
    private let kb = try! KnowledgeBase.bundled()

    /// The square knot as a person ties it (spec §14), written out by hand: left end across the front of
    /// both cores leaving a loop, right end laid over it, right end behind both cores, up through the loop,
    /// tighten; then the mirror image.
    func testSquareKnotOperationsByHand() throws {
        let recipe = try WeaveCompiler.compile(kb.entry("cobra-weave")!, variant: "cobra", repeats: 9)
        let ops = try ProcedureCompiler.operations(for: recipe, colours: ["L": "burgundy", "R": "burgundy", "C1": "forest green", "C2": "forest green"])
        XCTAssertEqual(ops.map(\.action), [.establish,
                                           .crossFront, .passOver, .crossBehind, .threadThroughLoop, .tighten,
                                           .crossFront, .passOver, .crossBehind, .threadThroughLoop, .tighten])
        XCTAssertEqual(ops.map { $0.activeStrands.first! }, ["L", "L", "R", "R", "R", "R", "L", "R", "R", "R", "L"])
        XCTAssertEqual(ops[1].crossings, [Crossing(cord: "C1", pass: .over), Crossing(cord: "C2", pass: .over)])
        XCTAssertEqual(ops[2].crossings, [Crossing(cord: "L", pass: .over)], "R is laid over L's end")
        XCTAssertEqual(ops[3].crossings, [Crossing(cord: "C2", pass: .under), Crossing(cord: "C1", pass: .under)])
        XCTAssertEqual(ops[4].throughLoopOf, "L")
        // Hands follow the side each end is on: L starts left, crosses right; the mirror half uses the other hands.
        XCTAssertEqual(ops[1].hands.first?.hand, .left)
        XCTAssertEqual(ops[2].hands.first?.hand, .right)
        XCTAssertEqual(ops[6].hands.first?.hand, .right)
        XCTAssertEqual(ops[7].hands.first?.hand, .left)
        XCTAssertEqual(ops.last?.post, ["L", "C1", "C2", "R"], "a square knot returns the ends to their sides")
        XCTAssertTrue(ops[1].requirements.contains(Requirement(kind: .crossing, strands: ["L", "C1"], detail: "L lies over C1")))
        XCTAssertTrue(ops[2].requirements.contains(Requirement(kind: .crossing, strands: ["R", "L"], detail: "R lies over L")))
        XCTAssertTrue(ops[5].requirements.contains { $0.kind == .unverifiable }, "tension is never claimed as checked")
        XCTAssertTrue(ops[0].requirements.contains(Requirement(kind: .strandColour, strands: ["C1"], detail: "forest green")))
    }

    func testOperationsThatDisagreeWithTheRecipeAreRejected() throws {
        let recipe = try WeaveCompiler.compile(kb.entry("cobra-weave")!, variant: "cobra", repeats: 1)
        var ops = try ProcedureCompiler.operations(for: recipe)
        let o = ops[2]
        // R laid under L's end instead of over it: the topology no longer matches the recipe.
        ops[2] = ProceduralOperation(id: o.id, technique: o.technique, action: o.action, activeStrands: o.activeStrands, hands: o.hands,
                                     crossings: [Crossing(cord: "L", pass: .under)], throughLoopOf: o.throughLoopOf, leavesLoop: o.leavesLoop,
                                     pre: o.pre, post: o.post, recipeStep: o.recipeStep, requirements: o.requirements, recovery: o.recovery)
        XCTAssertThrowsError(try ProcedureCompiler.validate(ops, against: recipe)) { XCTAssertEqual($0 as? ProcedureError, .crossingsDoNotMatchRecipe(step: 0)) }
        var skipped = try ProcedureCompiler.operations(for: recipe)
        skipped.remove(at: 2)
        XCTAssertThrowsError(try ProcedureCompiler.validate(skipped, against: recipe))
    }
}

final class GenerationTests: XCTestCase {
    private let kb = try! KnowledgeBase.bundled()
    private let colours = ["L": "burgundy", "R": "burgundy", "C1": "forest green", "C2": "forest green"]

    private func squareKnot() throws -> (WeaveRecipe, [ProceduralOperation]) {
        let recipe = try WeaveCompiler.compile(kb.entry("cobra-weave")!, variant: "cobra", repeats: 1)
        return (recipe, try ProcedureCompiler.operations(for: recipe, colours: colours))
    }

    func testPromptDescribesExactlyTheOperations() throws {
        let (recipe, ops) = try squareKnot()
        let request = ClipPlanner.request(for: ops, recipe: recipe, materials: MaterialSpec(strandColours: colours, referenceImages: [], setting: "vintage French atelier, oak jig"),
                                          strategy: .textToVideo)
        XCTAssertEqual(request.operations, ops.map(\.id))
        // First half: hands match the sides the ends are on; mirror half: the ends have swapped sides.
        XCTAssertTrue(request.prompt.contains("The left hand carries the burgundy working strand on the left across the front of both forest green core strands"), request.prompt)
        XCTAssertTrue(request.prompt.contains("The right hand lays the burgundy working strand on the right over the end of the burgundy working strand on the left"), request.prompt)
        XCTAssertTrue(request.prompt.contains("The right hand carries the burgundy working strand on the right across the front of both forest green core strands"), request.prompt)
        XCTAssertFalse(request.prompt.contains("hand carries the burgundy working strand on the left across the front of both forest green core strands, leaving an open loop on its starting side.\nThe left hand lays"), request.prompt)
        XCTAssertTrue(request.negativePrompt.contains("text"))
    }

    func testVerifierSeparatesVerifiedModelOpinionWrongAndUnseen() throws {
        let (_, ops) = try squareKnot()
        // A person watched the clip: R went UNDER L's end (wrong), crossings over cores were right, threading not seen.
        let human = ClipObservation(source: "human:reviewer", strandCount: 4, colours: colours,
                                    crossings: [["L", "C1"], ["L", "C2"], ["L", "R"]], coresMoved: false)
        let findings = ClipVerifier.verify(ops, against: human)
        func status(_ detail: String) -> Finding.Status? { findings.first { $0.requirement.detail == detail }?.status }
        XCTAssertEqual(status("L lies over C1"), .verified)
        XCTAssertEqual(status("R lies over L"), .inconsistent)
        XCTAssertEqual(status("R comes up through the loop of L"), .ambiguous)
        XCTAssertEqual(status("knot tension and evenness"), .unverifiable)
        // The same correct observation from a model is only "consistent", never "verified".
        let model = ClipObservation(source: "model:any", strandCount: 4)
        XCTAssertEqual(ClipVerifier.verify(ops, against: model).first { $0.requirement.kind == .strandCount }?.status, .consistentByModel)
    }

    func testRecoveryFollowsEvidenceAndBudget() throws {
        let (_, ops) = try squareKnot()
        let wrongCrossing = ClipVerifier.verify(ops, against: ClipObservation(source: "human:r", strandCount: 4, colours: colours,
            crossings: [["L", "C1"], ["L", "C2"], ["L", "R"], ["C2", "R"], ["C1", "R"], ["C1", "L"], ["C2", "L"], ["R", "L"]],
            threaded: [["R", "L"]], coresMoved: false, finalOrder: ["L", "C1", "C2", "R"]))
        let vace = ProviderCapabilities(strategies: [.referenceVideo, .imageToVideo], maxSeconds: 5, nativeAudio: false, usdPerSecond: 0.10)
        let textOnly = ProviderCapabilities(strategies: [.textToVideo], maxSeconds: 10, nativeAudio: true, usdPerSecond: 0.10)
        let budget = Budget(maxAttempts: 3, maxUSD: 5)
        // Wrong topology from words alone: switch to a verified reference motion when the provider supports it.
        guard case .switchStrategy(.referenceVideo, _) = RecoveryPlanner.decide(wrongCrossing, ops: ops, used: .textToVideo, capabilities: vace, budget: budget, clipSeconds: 5) else { return XCTFail() }
        // Without that ability, split the failing operations out rather than retrying the whole clip.
        guard case .split = RecoveryPlanner.decide(wrongCrossing, ops: ops, used: .textToVideo, capabilities: textOnly, budget: budget, clipSeconds: 5) else { return XCTFail() }
        // Out of budget: stop generating and fall back to a verified clip or a real demonstration.
        let spent = Budget(maxAttempts: 3, maxUSD: 5, attempts: 3, spentUSD: 1.5)
        guard case .useVerifiedClipOrDemonstration = RecoveryPlanner.decide(wrongCrossing, ops: ops, used: .referenceVideo, capabilities: vace, budget: spent, clipSeconds: 5) else { return XCTFail() }
        // A clean model-only check is accepted, but stays experimental.
        let clean = ops.flatMap(\.requirements).filter { $0.kind != .unverifiable }.map { Finding(operation: "x", requirement: $0, status: .consistentByModel) }
        XCTAssertEqual(RecoveryPlanner.decide(clean, ops: ops, used: .referenceVideo, capabilities: vace, budget: budget, clipSeconds: 5), .accept(experimental: true))
    }
}

final class VideoLayoutTests: XCTestCase {
    private let kb = try! KnowledgeBase.bundled()

    /// The drawing shows every crossing the recipe defines, with the recipe's cord on top, and no
    /// crossing the recipe does not explain. Through-loop moves go under the near side of the loop, then over the far side.
    func testDrawnCrossingsAreExactlyTheRecipes() throws {
        for (entry, variant, repeats) in [("cobra-weave", "cobra", 1), ("cobra-weave", "cobra", 9), ("cobra-weave", "spiral", 4), ("flat-braid-3", "flat", 6)] {
            let recipe = try WeaveCompiler.compile(kb.entry(entry)!, variant: variant, repeats: repeats)
            let layout = WeaveLayout(recipe)
            XCTAssertEqual(layout.unexplained.count, 0, "\(variant) has crossings the recipe does not define at \(layout.unexplained)")
            for step in recipe.steps {
                let marks = layout.crossings.filter { $0.step == step.index }
                XCTAssertEqual(marks.count, step.crossings.count + (step.throughLoopOf == nil ? 0 : 2), "\(variant) step \(step.index) draws extra crossings")
                for crossing in step.crossings {
                    let expected = crossing.pass == .over ? (step.cord, crossing.cord) : (crossing.cord, step.cord)
                    XCTAssertEqual(marks.filter { Set([$0.over, $0.under]) == Set([step.cord, crossing.cord]) }.map { [$0.over, $0.under] },
                                   [[expected.0, expected.1]], "\(variant) step \(step.index) with \(crossing.cord)")
                }
                if let loop = step.throughLoopOf {
                    let through = marks.filter { Set([$0.over, $0.under]) == Set([step.cord, loop]) }.sorted { $0.appearsAt < $1.appearsAt }
                    XCTAssertEqual(through.map(\.over), [loop, step.cord], "\(variant) step \(step.index) through the loop of \(loop)")
                }
            }
        }
    }

    /// Each unique move is taught once; more repeats of the same knot must not lengthen the video.
    func testVideoTeachesUniqueMovesOnceWhateverTheLength() throws {
        let agent = CraftAgent(knowledge: kb)
        func duration(knots: Int) throws -> Double {
            let features = [("flat-profile", 0.9), ("side-bumps", 0.9), ("bumps-alternate-sides", 0.9), ("front-horizontal-bars", 0.9)]
            let observation = Observation(source: .userConfirmed, provenanceVerified: false,
                                          features: features.map { ObservedFeature(feature: $0.0, region: .body, confidence: $0.1) },
                                          colours: ["#7A322D", "#414934"], repeatUnits: Estimate(value: knots, confidence: 0.9), notes: nil)
            let storyboard = try XCTUnwrap(GuideStoryboard(result: agent.run(observation)))
            return GuideRenderer(storyboard: storyboard, photo: nil).duration
        }
        XCTAssertEqual(try duration(knots: 2), try duration(knots: 30), accuracy: 0.001)
        XCTAssertLessThan(try duration(knots: 9), 60, "4 taught moves, a repeat instruction and cards")
    }

    func testPhotoPaletteFindsTheTwoCordColours() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Examples/keychain-photo.jpg")
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let palette = PaletteExtractor.extract(from: try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil)))
        // Sampled from the photo by hand: burgundy cord ≈ (162,46,44), muted green cord ≈ (72,80,65) and (36,48,27).
        // So: one strongly red colour, one where green is the strongest channel; no beige background or leather brown.
        XCTAssertEqual(palette.count, 2, "\(palette.map(\.colour.hex))")
        let top = palette.map(\.colour)
        XCTAssertTrue(top.contains { $0.r > $0.g + 0.15 && $0.r > $0.b + 0.1 }, "\(top.map(\.hex))")
        XCTAssertTrue(top.contains { $0.g > $0.r && $0.g > $0.b }, "\(top.map(\.hex))")
    }
}

final class AgentTests: XCTestCase {
    private let kb = try! KnowledgeBase.bundled()

    private func observation(_ features: [(String, Region, Double)], colours: [String] = ["red"], repeats: Estimate? = nil) -> Observation {
        Observation(source: .handAnnotated, provenanceVerified: false, features: features.map { ObservedFeature(feature: $0.0, region: $0.1, confidence: $0.2) },
                    colours: colours, repeatUnits: repeats, notes: nil)
    }

    func testKeychainPhotoReasoning() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Examples/keychain-observation.json")
        let result = CraftAgent(knowledge: kb).run(try JSONDecoder().decode(Observation.self, from: Data(contentsOf: url)))
        let a = result.assessment
        XCTAssertEqual(a.decision, .proceedWithLimitations)
        XCTAssertTrue(a.limitations.contains { $0.contains("core-partly-visible") }, "unexplained features are reported")
        XCTAssertTrue(a.limitations.contains { $0.contains("No animation renderer") }, "the agent knows it cannot make the video yet")
        XCTAssertTrue(a.limitations.contains { $0.contains("Stitched leather sleeve: recognised, but I have no method") })
        XCTAssertTrue(a.assumptions.contains { $0.contains("Colours from the photo: working end L #7E2A3B") })

        let plan = try XCTUnwrap(result.plan)
        guard case .weave(_, let recipe) = plan.first(where: { if case .weave = $0 { true } else { false } }) else { return XCTFail("no body step") }
        XCTAssertEqual(recipe.entry, "cobra-weave")
        XCTAssertEqual(recipe.variant, "cobra")
        XCTAssertEqual(recipe.repeats, 9)
        let order = plan.compactMap { step -> String? in
            switch step {
            case .manual(let id, _, _, _), .unsupported(let id, _): id
            case .weave(_, let r): r.entry
            case .gather: nil
            }
        }
        XCTAssertEqual(order, ["ring-and-larks-head", "leather-sleeve", "cobra-weave", "whipping-wrap", "cut-tassel"])
    }

    func testUnknownBodyIsDeclined() {
        let result = CraftAgent(knowledge: kb).run(observation([("round-profile", .body, 0.9), ("ring-hardware", .start, 0.9)]))
        XCTAssertEqual(result.assessment.decision, .decline)
        XCTAssertNil(result.plan)
    }

    func testFlatBraidPhotoWithRendererProceedsWithoutRendererLimitation() {
        let features: [(String, Region, Double)] = [("flat-profile", .body, 0.9), ("three-strand-zigzag", .body, 0.9)]
        let with = CraftAgent(knowledge: kb, capabilities: Capabilities(animates: ["flat-braid-3"])).run(observation(features))
        let without = CraftAgent(knowledge: kb).run(observation(features))
        guard case .weave(_, let recipe)? = with.plan?.last else { return XCTFail("no weave step") }
        XCTAssertEqual(recipe.entry, "flat-braid-3")
        XCTAssertFalse(with.assessment.limitations.contains { $0.contains("No animation renderer") })
        XCTAssertTrue(without.assessment.limitations.contains { $0.contains("No animation renderer") })
    }

    func testEquallyGoodBodiesMakeTheAgentAsk() throws {
        let cobra = kb.entry("cobra-weave")!
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(cobra)) as! [String: Any]
        object["id"] = "cobra-twin"
        let twin = try JSONDecoder().decode(KnowledgeEntry.self, from: JSONSerialization.data(withJSONObject: object))
        let knowledge = try KnowledgeBase(features: kb.features, entries: [cobra, twin])
        let result = CraftAgent(knowledge: knowledge).run(observation([("flat-profile", .body, 1), ("side-bumps", .body, 1),
                                                                       ("bumps-alternate-sides", .body, 1), ("front-horizontal-bars", .body, 1)]))
        XCTAssertEqual(result.assessment.decision, .askUser)
        XCTAssertNil(result.plan)
    }
}
