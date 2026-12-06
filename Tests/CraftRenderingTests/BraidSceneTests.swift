import XCTest
import CraftCore
import CraftRendering

final class BraidSceneTests: XCTestCase {
    private let fractions = [0, 0.1, 0.25, 0.49, 0.5, 0.51, 0.75, 0.9, 1.0]

    private func scene(_ count: Int) throws -> BraidScene {
        BraidScene(recipe: try FlatBraidCompiler.compile(FlatBraidParameters(crossings: count)))
    }

    /// Distance from a point to a polyline, computed independently of the scene's sampling.
    private func distance(_ p: ScenePoint, _ points: [ScenePoint]) -> Double {
        zip(points, points.dropFirst()).map { a, b in
            let dx = b.x - a.x, dy = b.y - a.y
            let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / max(dx * dx + dy * dy, .ulpOfOne)))
            let x = a.x + t * dx - p.x, y = a.y + t * dy - p.y
            return (x * x + y * y).squareRoot()
        }.min() ?? .infinity
    }

    /// The strand a viewer sees at a point: the last one drawn there.
    private func visible(at p: ScenePoint, in segments: [StrandSegment]) -> [Strand] {
        segments.filter { distance(p, $0.points) < 1e-9 }.map(\.strand)
    }

    /// Height of a strand's path where it passes through a point, if it does.
    private func height(of strand: Strand, at p: ScenePoint, in segments: [StrandSegment]) -> Double? {
        segments.first { $0.role == .strand && $0.strand == strand }?.points
            .first { abs($0.x - p.x) < 1e-9 && abs($0.y - p.y) < 1e-9 }?.z
    }

    /// At every fractional progress, each crossing that has been reached shows the IR's over strand on top
    /// of its under strand, both in 2D drawing order and in 3D height, and a crossing not yet reached is not drawn.
    func testVisibleOverUnderOrderAtEveryFractionalCrossing() throws {
        for count in [6, 7, 24] {
            let scene = try scene(count)
            for k in 0..<count {
                for f in fractions {
                    let frame = scene.frame(at: Double(k) + f)
                    for (j, op) in scene.recipe.operations.enumerated() {
                        let stack = visible(at: scene.crossingPoint(ofOperation: j), in: frame.segments)
                        let reached = j < k || (j == k && f >= 0.5)
                        if reached {
                            XCTAssertEqual(stack.last, op.over, "top at crossing \(j), progress \(Double(k) + f), \(count) crossings")
                            XCTAssertTrue(stack.contains(op.under), "under at crossing \(j), progress \(Double(k) + f)")
                            XCTAssertEqual(Set(stack), [op.over, op.under])
                            let point = scene.crossingPoint(ofOperation: j)
                            let over = try XCTUnwrap(height(of: op.over, at: point, in: frame.segments))
                            let under = try XCTUnwrap(height(of: op.under, at: point, in: frame.segments))
                            XCTAssertEqual(over, BraidScene.crossingLift, accuracy: 1e-12, "over height at crossing \(j)")
                            XCTAssertEqual(under, -BraidScene.crossingLift, accuracy: 1e-12, "under height at crossing \(j)")
                        } else {
                            XCTAssertTrue(stack.isEmpty, "crossing \(j) drawn early at progress \(Double(k) + f)")
                        }
                    }
                }
            }
        }
    }

    /// Each strand is one unbroken path from the anchor to its free end, every overpass is a piece of
    /// the IR's over strand, and at whole-number progress each free end sits in the lane the IR records.
    func testStrandContinuityAndIdentity() throws {
        let scene = try scene(6)
        let step = 1.0 / Double(BraidScene.samplesPerOperation)
        for k in 0...6 {
            for f in (k == 6 ? [0] : fractions) {
                let frame = scene.frame(at: Double(k) + f)
                let paths = frame.segments.filter { $0.role == .strand }
                XCTAssertEqual(paths.map(\.strand).sorted { $0.rawValue < $1.rawValue }, Strand.allCases)
                for path in paths {
                    let start = scene.recipe.initial.lane(of: path.strand)!
                    XCTAssertEqual(path.points.first, ScenePoint(x: Double(start.rawValue), y: -BraidScene.leadLength, z: 0))
                    for (a, b) in zip(path.points, path.points.dropFirst()) {
                        XCTAssertGreaterThan(b.y, a.y, "\(path.strand) runs backwards")
                        XCTAssertLessThanOrEqual(abs(b.x - a.x), 0.2, "\(path.strand) jumps sideways")
                        XCTAssertLessThanOrEqual(abs(b.z - a.z), 0.05, "\(path.strand) jumps in height")
                        XCTAssertLessThanOrEqual(b.y - a.y, max(step, BraidScene.leadLength, BraidScene.tailLength) + 1e-12)
                    }
                    if f == 0 {
                        let lane = scene.recipe.arrangement(afterCompleting: k).lane(of: path.strand)!
                        XCTAssertEqual(path.points.last!.x, Double(lane.rawValue), accuracy: 1e-12)
                        XCTAssertEqual(path.points.last!.y, Double(k) + BraidScene.tailLength, accuracy: 1e-12)
                        XCTAssertEqual(path.points.last!.z, 0, accuracy: 1e-12, "free end off the braid plane between crossings")
                    }
                }
                for overpass in frame.segments where overpass.role == .overpass {
                    let op = scene.recipe.operations[overpass.operation!]
                    XCTAssertEqual(overpass.strand, op.over)
                    let path = paths.first { $0.strand == op.over }!.points
                    XCTAssertTrue(overpass.points.allSatisfy(path.contains), "overpass leaves strand \(op.over)")
                }
            }
        }
    }

    func testProgressIsClampedAndDeterministic() throws {
        let scene = try scene(6)
        XCTAssertEqual(scene.frame(at: -1), scene.frame(at: 0))
        XCTAssertEqual(scene.frame(at: 99), scene.frame(at: 6))
        XCTAssertEqual(scene.frame(at: .nan), scene.frame(at: 0))
        XCTAssertEqual(scene.frame(at: 2.37), scene.frame(at: 2.37))
        XCTAssertEqual(scene.frame(at: 2.37).currentOperation, 2)
        XCTAssertNil(scene.frame(at: 6).currentOperation)
        XCTAssertEqual(scene.guide.count, 3)
        XCTAssertTrue(scene.guide.allSatisfy { $0.role == .strand && $0.points.last!.y == 6 })
    }
}
