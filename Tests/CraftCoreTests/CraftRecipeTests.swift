import XCTest
@testable import CraftCore
final class CraftRecipeTests: XCTestCase {
    func testSequence() throws {
        let r = try CraftRecipe.flatBraid(count: 6)
        XCTAssertEqual(r.crossings[0].after, [.b,.a,.c])
        XCTAssertEqual(r.crossings[1].after, [.b,.c,.a])
        XCTAssertEqual(r.crossings[5].after, [.a,.b,.c])
        XCTAssertEqual(r.crossings[1].over, .c)
        XCTAssertEqual(r.crossings[1].under, .a)
        XCTAssertNotNil(r.instruction(at: 0))
        XCTAssertNil(r.instruction(at: 6))
    }
    func testBounds() {
        XCTAssertThrowsError(try CraftRecipe.flatBraid(count: 0))
        XCTAssertThrowsError(try CraftRecipe.flatBraid(count: 25))
    }
    func testCorruptedIRRejected() throws {
        let r = try CraftRecipe.flatBraid(count: 2)
        let a = r.crossings[0]
        let bad = Crossing(side: a.side, before: a.before, after: a.after, over: a.under, under: a.over)
        XCTAssertThrowsError(try CraftRecipe(title: r.title, initial: r.initial, crossings: [bad,r.crossings[1]]).validate())
    }
    func testRoundTrip() throws {
        let r = try CraftRecipe.flatBraid(count: 12)
        let decoded = try JSONDecoder().decode(CraftRecipe.self, from: JSONEncoder().encode(r))
        try decoded.validate()
        XCTAssertEqual(r, decoded)
    }
    func testInvalidInitial() throws {
        let r = try CraftRecipe.flatBraid(count: 2)
        XCTAssertThrowsError(try CraftRecipe(title: r.title, initial: [.a,.a,.c], crossings: r.crossings).validate())
    }
}
