import CraftCore
import Foundation

// Deterministic schematic geometry for a validated flat braid recipe, independent of any UI framework.
// It lays the braid out as a lane diagram: x is the lane (0 left, 1 centre, 2 right), y counts
// crossings downward from the anchor, and z is height above the braid plane: the over strand rises and
// the under strand dips at each crossing. It visualises crossing order only; it is not physical motion.

public struct ScenePoint: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let z: Double
    public init(x: Double, y: Double, z: Double = 0) {
        self.x = x
        self.y = y
        self.z = z
    }
}

public enum SegmentRole: Equatable, Sendable {
    /// A strand's whole visible path, from the anchor through every drawn crossing to its free end.
    case strand
    /// The part of the over strand around one crossing, drawn on top so it covers the under strand there.
    case overpass
}

public struct StrandSegment: Equatable, Sendable {
    public let strand: Strand
    /// The crossing an overpass belongs to; nil for whole strand paths.
    public let operation: Int?
    public let role: SegmentRole
    public let points: [ScenePoint]
}

public struct BraidFrame: Equatable, Sendable {
    /// Progress clamped to 0...operations.count; the integer part counts completed crossings.
    public let progress: Double
    public let completed: Int
    /// The operation being performed, or the next one when progress is a whole number. Nil when finished.
    public let currentOperation: Int?
    /// Back-to-front drawing order: three strand paths, then one overpass per crossing reached.
    public let segments: [StrandSegment]
}

public struct BraidScene: Sendable {
    public static let samplesPerOperation = 24
    public static let leadLength = 0.45
    public static let tailLength = 0.4
    /// Fraction of an operation, either side of its crossing point, covered by the overpass.
    public static let overpassReach = 0.25
    /// Height of the over strand above, and depth of the under strand below, the braid plane at a
    /// crossing point, in lane units. A 3D cord thinner than this never intersects the strand it crosses.
    public static let crossingLift = 0.22

    public let recipe: CraftRecipe
    /// The complete braid without free ends, for drawing the path still to come.
    public let guide: [StrandSegment]

    public init(recipe: CraftRecipe) {
        self.recipe = recipe
        guide = Self.segments(recipe: recipe, progress: Double(recipe.operations.count), includeTails: false)
            .filter { $0.role == .strand }
    }

    /// The point where the two moving strands cross during an operation.
    public func crossingPoint(ofOperation index: Int) -> ScenePoint {
        let op = recipe.operations[index]
        return ScenePoint(x: Double(op.from.rawValue + Lane.centre.rawValue) / 2, y: Double(index) + 0.5)
    }

    public func frame(at progress: Double) -> BraidFrame {
        let n = recipe.operations.count
        let p = progress.isFinite ? min(max(progress, 0), Double(n)) : 0
        let completed = min(Int(p.rounded(.down)), n)
        return BraidFrame(progress: p, completed: completed, currentOperation: completed < n ? completed : nil,
                          segments: Self.segments(recipe: recipe, progress: p, includeTails: true))
    }

    private static func segments(recipe: CraftRecipe, progress p: Double, includeTails: Bool) -> [StrandSegment] {
        var paths: [Strand: [ScenePoint]] = [:]
        for (lane, strand) in recipe.initial.strands.enumerated() {
            paths[strand] = [ScenePoint(x: Double(lane), y: -leadLength), ScenePoint(x: Double(lane), y: 0)]
        }
        var overpasses: [StrandSegment] = []
        var latest: CrossingOperation?

        for op in recipe.operations {
            let fraction = min(1, p - Double(op.index))
            guard fraction > 0 else { break }
            latest = op
            let steps = Int((fraction * Double(samplesPerOperation)).rounded(.up))
            let ts = (1...steps).map { min(fraction, Double($0) / Double(samplesPerOperation)) }
            func point(_ strand: Strand, _ t: Double) -> ScenePoint {
                let x0 = Double(op.pre.lane(of: strand)!.rawValue), x1 = Double(op.post.lane(of: strand)!.rawValue)
                let lift = strand == op.over ? crossingLift : strand == op.under ? -crossingLift : 0
                return ScenePoint(x: x0 + (x1 - x0) * t * t * (3 - 2 * t), y: Double(op.index) + t, z: lift * sin(.pi * t))
            }
            for strand in op.pre.strands { paths[strand]! += ts.map { point(strand, $0) } }
            let reach = ts.filter { abs($0 - 0.5) <= overpassReach }
            if reach.count >= 2 {
                overpasses.append(StrandSegment(strand: op.over, operation: op.index, role: .overpass, points: reach.map { point(op.over, $0) }))
            }
        }

        if includeTails {
            for strand in Strand.allCases {
                let head = paths[strand]!.last!
                let tail = ScenePoint(x: head.x, y: head.y + tailLength, z: head.z)
                paths[strand]!.append(tail)
                // An overpass that ends at the moving head continues down the free end, so the
                // gap around it never cuts across its own strand.
                if let last = overpasses.last, last.strand == strand, last.points.last == head {
                    overpasses[overpasses.count - 1] = StrandSegment(strand: strand, operation: last.operation,
                                                                     role: .overpass, points: last.points + [tail])
                }
            }
        }
        // During a crossing the free ends of the two moving strands meet; keep the over strand's end on top.
        let order = latest.map { op in op.pre.strands.filter { $0 != op.under && $0 != op.over } + [op.under, op.over] }
            ?? recipe.initial.strands
        return order.map { StrandSegment(strand: $0, operation: nil, role: .strand, points: paths[$0]!) } + overpasses
    }
}
