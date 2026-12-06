import XCTest
@testable import CraftCore

final class CraftRecipeTests: XCTestCase {
    private func braid(_ count: Int) throws -> CraftRecipe { try FlatBraidCompiler.compile(FlatBraidParameters(crossings: count)) }

    func testSequence() throws {
        let r = try braid(6)
        XCTAssertEqual(r.operations[0].post, Arrangement([.b, .a, .c]))
        XCTAssertEqual(r.operations[1].post, Arrangement([.b, .c, .a]))
        XCTAssertEqual(r.operations[5].post, Arrangement([.a, .b, .c]))
        XCTAssertEqual(r.operations[1].over, .c)
        XCTAssertEqual(r.operations[1].under, .a)
        XCTAssertEqual(r.instruction(at: 0, in: .english), "Bring strand A from the left over strand B into the centre.")
        XCTAssertNil(r.instruction(at: 6, in: .english))
        XCTAssertEqual(r.physicalValidation, .notPerformed)
    }

    func testBounds() {
        XCTAssertThrowsError(try braid(0)) { XCTAssertEqual($0 as? RecipeError, .crossingCountOutOfRange(0)) }
        XCTAssertThrowsError(try braid(25)) { XCTAssertEqual($0 as? RecipeError, .crossingCountOutOfRange(25)) }
        XCTAssertNoThrow(try braid(24))
    }

    func testCorruptedIRRejected() throws {
        let r = try braid(2)
        let a = r.operations[0]
        let bad = CrossingOperation(index: 0, dependsOn: nil, from: a.from, over: a.under, under: a.over, pre: a.pre, post: a.post)
        let recipe = CraftRecipe(technique: r.technique, title: r.title, anchor: r.anchor, initial: r.initial,
                                 operations: [bad, r.operations[1]], physicalValidation: .notPerformed)
        XCTAssertThrowsError(try RecipeValidator.validate(recipe)) { XCTAssertEqual($0 as? RecipeError, .wrongOverStrand(0)) }
    }

    func testRoundTrip() throws {
        let r = try braid(12)
        let decoded = try JSONDecoder().decode(CraftRecipe.self, from: JSONEncoder().encode(r))
        XCTAssertEqual(r, decoded)
    }

    func testInvalidInitial() throws {
        let r = try braid(2)
        let recipe = CraftRecipe(technique: r.technique, title: r.title, anchor: r.anchor, initial: Arrangement([.a, .a, .c]),
                                 operations: r.operations, physicalValidation: .notPerformed)
        XCTAssertThrowsError(try RecipeValidator.validate(recipe)) { XCTAssertEqual($0 as? RecipeError, .invalidInitialArrangement) }
    }

    /// Every strand keeps its identity and each crossing starts exactly where the previous one ended.
    /// The expected arrangements were worked out by hand: alternating left and right crossings cycle every six.
    func testCrossingContinuity() throws {
        let cycle: [[Strand]] = [[.b, .a, .c], [.b, .c, .a], [.c, .b, .a], [.c, .a, .b], [.a, .c, .b], [.a, .b, .c]]
        for count in FlatBraidRules.supportedCrossings {
            let r = try braid(count)
            XCTAssertEqual(r.operations.count, count)
            for (i, op) in r.operations.enumerated() {
                XCTAssertEqual(op.pre, r.arrangement(afterCompleting: i))
                XCTAssertEqual(op.post.strands, cycle[i % 6], "crossing \(i) of \(count)")
                XCTAssertEqual(op.from, i.isMultiple(of: 2) ? .left : .right)
                XCTAssertEqual(op.post.lane(of: op.over), .centre)
                XCTAssertEqual(op.post.lane(of: op.under), op.from)
                XCTAssertEqual(op.post[op.from == .left ? .right : .left], op.pre[op.from == .left ? .right : .left])
            }
        }
    }

    // MARK: Lesson text

    /// Every sentence in every language names the IR's over strand before its under strand and the side it
    /// comes from. The expected forms are written out here, independently of the phrasing code.
    func testLessonTextAgreesWithIRInEveryLanguage() throws {
        let forms: [LessonLanguage: (strand: (String) -> String, left: String, right: String)] = [
            .english: ({ "strand \($0) " }, "from the left", "from the right"),
            .german: ({ "Strang \($0) " }, "von links", "von rechts"),
            .simplifiedChinese: ({ "\($0) 线" }, "左侧", "右侧"),
        ]
        XCTAssertEqual(Set(forms.keys), Set(LessonLanguage.allCases))
        let r = try braid(24)
        for (language, form) in forms {
            for op in r.operations {
                let text = op.instruction(in: language)
                let over = try XCTUnwrap(text.range(of: form.strand(op.over.label)), "\(language) op \(op.index): \(text)")
                let under = try XCTUnwrap(text.range(of: form.strand(op.under.label)), "\(language) op \(op.index): \(text)")
                XCTAssertLessThan(over.lowerBound, under.lowerBound, "\(language) op \(op.index): \(text)")
                let (side, other) = op.from == .left ? (form.left, form.right) : (form.right, form.left)
                XCTAssertTrue(text.contains(side), "\(language) op \(op.index): \(text)")
                XCTAssertFalse(text.contains(other), "\(language) op \(op.index): \(text)")
            }
        }
        XCTAssertEqual(r.instruction(at: 1, in: .german), "Lege Strang C von rechts über Strang A in die Mitte.")
        XCTAssertEqual(r.instruction(at: 1, in: .simplifiedChinese), "把右侧的 C 线压过 A 线，放到中间。")
        XCTAssertEqual(r.operations[1].post.spokenDescription(in: .german), "Links B, Mitte C, rechts A")
        XCTAssertEqual(r.operations[1].post.spokenDescription(in: .simplifiedChinese), "左 B，中 C，右 A")
    }

    func testLessonLanguageFollowsPreferredLanguages() {
        XCTAssertEqual(LessonLanguage(preferred: ["de-CH"]), .german)
        XCTAssertEqual(LessonLanguage(preferred: ["zh-Hans-CN"]), .simplifiedChinese)
        XCTAssertEqual(LessonLanguage(preferred: ["zh"]), .simplifiedChinese)
        XCTAssertEqual(LessonLanguage(preferred: ["zh-TW", "de"]), .german)
        XCTAssertEqual(LessonLanguage(preferred: ["zh-Hant", "fr"]), .english)
        XCTAssertEqual(LessonLanguage(preferred: ["fr", "en-GB"]), .english)
        XCTAssertEqual(LessonLanguage(preferred: []), .english)
    }

    // MARK: Malformed recipes fail closed at decoding

    private func decode(_ mutate: (inout [String: Any]) -> Void) throws -> CraftRecipe {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(try braid(6))) as! [String: Any]
        mutate(&json)
        return try JSONDecoder().decode(CraftRecipe.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func mutateOperation(_ index: Int, _ change: @escaping (inout [String: Any]) -> Void) -> (inout [String: Any]) -> Void {
        { json in
            var ops = json["operations"] as! [[String: Any]]
            change(&ops[index])
            json["operations"] = ops
        }
    }

    func testMalformedRecipesRejected() throws {
        let cases: [(String, (inout [String: Any]) -> Void, RecipeError)] = [
            ("future schema", { $0["schemaVersion"] = 2 }, .unsupportedSchemaVersion(2)),
            ("unknown technique version", { $0["technique"] = ["name": "flat-braid-3", "version": 2] },
             .unsupportedTechnique(TechniqueID(name: "flat-braid-3", version: 2))),
            ("unknown technique", { $0["technique"] = ["name": "four-strand-round", "version": 1] },
             .unsupportedTechnique(TechniqueID(name: "four-strand-round", version: 1))),
            ("no operations", { $0["operations"] = [Any]() }, .crossingCountOutOfRange(0)),
            ("too many operations", { json in
                let ops = json["operations"] as! [Any]
                json["operations"] = Array(repeating: ops, count: 5).flatMap { $0 }
            }, .crossingCountOutOfRange(30)),
            ("skipped operation", { json in
                var ops = json["operations"] as! [Any]
                ops.remove(at: 2)
                json["operations"] = ops
            }, .operationOutOfOrder(2)),
            ("first operation with a dependency", mutateOperation(0) { $0["dependsOn"] = 0 }, .brokenDependency(0)),
            ("dependency on a non-adjacent operation", mutateOperation(3) { $0["dependsOn"] = 1 }, .brokenDependency(3)),
            ("missing dependency", mutateOperation(3) { $0["dependsOn"] = nil }, .brokenDependency(3)),
            ("pre-state does not follow previous post-state", mutateOperation(2) { $0["pre"] = ["c", "b", "a"] }, .discontinuousState(2)),
            ("same side twice", mutateOperation(1) { $0["from"] = Lane.left.rawValue }, .wrongOuterLane(1)),
            ("crossing from the centre", mutateOperation(1) { $0["from"] = Lane.centre.rawValue }, .wrongOuterLane(1)),
            ("wrong strand on top", mutateOperation(3) { $0["over"] = "b" }, .wrongOverStrand(3)),
            ("wrong strand beneath", mutateOperation(2) { $0["under"] = "a" }, .wrongUnderStrand(2)),
            ("post-state unchanged", mutateOperation(4) { $0["post"] = $0["pre"] }, .invalidPostState(4)),
            ("physical review with no evidence", { $0["physicalValidation"] = ["reviewed": ["_0": [Any]()]] },
             .physicalReviewWithoutEvidence),
            ("physical review with blank evidence", { $0["physicalValidation"] = ["reviewed": ["_0": [
                ["kind": "photograph", "reference": "", "reviewer": "", "date": ""]]]] },
             .physicalReviewWithoutEvidence),
        ]
        for (name, mutate, expected) in cases {
            XCTAssertThrowsError(try decode(mutate), name) { XCTAssertEqual($0 as? RecipeError, expected, name) }
        }
    }

    func testStructurallyInvalidJSONRejected() {
        XCTAssertThrowsError(try decode { $0["initial"] = ["a", "b", "d"] }) { XCTAssertTrue($0 is DecodingError) }
        XCTAssertThrowsError(try decode { $0["physicalValidation"] = nil }) { XCTAssertTrue($0 is DecodingError) }
        XCTAssertThrowsError(try decode { $0["anchor"] = "tiedToRing" }) { XCTAssertTrue($0 is DecodingError) }
    }

    func testRecordedPhysicalEvidenceIsAccepted() throws {
        let r = try decode { $0["physicalValidation"] = ["reviewed": ["_0": [
            ["kind": "photograph", "reference": "evidence/2027-01-braid-01.jpg", "reviewer": "Reviewer name", "date": "2027-01-10"]]]] }
        guard case .reviewed(let evidence) = r.physicalValidation else { return XCTFail("expected review") }
        XCTAssertEqual(evidence.count, 1)
    }
}
