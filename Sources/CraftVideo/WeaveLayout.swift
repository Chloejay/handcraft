import Foundation
import CraftKnowledge

// Deterministic schematic geometry for any validated `WeaveRecipe`. Steps that make up one knot
// (from a step that leaves a loop to the step that tightens) share a band; every other step has
// its own. Each over/under the drawing shows comes from a step of the recipe; a geometric crossing
// the recipe does not explain is recorded in `unexplained` so tests can reject the layout.

public struct Point: Equatable, Sendable {
    public var x: Double, y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

public struct CordPath: Sendable {
    public let cord: String
    public let group: Int
    /// The step that moves this cord in this band; nil when the cord just continues down.
    public let step: Int?
    /// Where the cord hangs before its move; drawn as soon as the band starts.
    public let rest: [Point]
    /// The move itself, drawn progressively while its step plays. Empty for cords that do not move.
    public let action: [Point]
}

public struct CrossingMark: Sendable {
    public let point: Point
    public let over: String
    public let under: String
    /// Index into `paths` of the cord on top, and the arc position of the crossing along it.
    public let overPath: Int
    public let overPart: Part
    public let overArc: Double
    /// Progress (in steps) at which both cords have reached this point.
    public let appearsAt: Double
    /// The recipe step whose move makes this crossing.
    public let step: Int

    public enum Part: Sendable { case rest, action }
}

public struct WeaveLayout: Sendable {
    public static let bandHeight = 1.6

    public let recipe: WeaveRecipe
    /// Step indices in each band.
    public let groups: [[Int]]
    public let paths: [CordPath]
    public let crossings: [CrossingMark]
    public let unexplained: [Point]
    public let minX: Double, maxX: Double

    public init(_ recipe: WeaveRecipe) {
        self.recipe = recipe
        var groups: [[Int]] = [], current: [Int] = []
        var open = false
        for step in recipe.steps {
            current.append(step.index)
            if step.leavesLoop { open = true }
            if step.tighten || !open { groups.append(current); current = []; open = false }
        }
        if !current.isEmpty { groups.append(current) }
        self.groups = groups

        let fixed = Set(recipe.cords.filter { recipe.fixedRoles.contains($0.role) }.map(\.id))
        let initial = recipe.cords.map(\.id)
        func xs(_ order: [String]) -> [String: Double] { Self.positions(order, fixed: fixed, initial: initial) }

        var paths: [CordPath] = []
        for (g, members) in groups.enumerated() {
            let first = recipe.steps[members.first!], last = recipe.steps[members.last!]
            let top = xs(first.pre), bottom = xs(last.post)
            let y0 = Double(g) * Self.bandHeight
            func p(_ x: Double, _ y: Double) -> Point { Point(x, y0 + y * Self.bandHeight) }
            let moved = Dictionary(uniqueKeysWithValues: members.map { (recipe.steps[$0].cord, $0) })
            // Which side each loop is left on: away from the direction its cord travels.
            var outward: [String: Double] = [:]
            for s in members where recipe.steps[s].leavesLoop {
                let step = recipe.steps[s]
                outward[step.cord] = xs(step.post)[step.cord]! >= top[step.cord]! ? -1 : 1
            }
            for cord in first.pre {
                let xTop = top[cord]!, xBottom = bottom[cord]!
                guard let s = moved[cord] else {
                    paths.append(CordPath(cord: cord, group: g, step: nil, rest: Self.smooth([p(xTop, 0), p(xBottom, 1)]), action: []))
                    continue
                }
                let step = recipe.steps[s]
                let xEnd = xs(step.post)[cord]!
                let dir: Double = xEnd >= xTop ? 1 : -1, o = -dir
                if step.leavesLoop {
                    let loop = [p(xTop, 0), p(xTop + o * 0.42, 0.3), p(xTop + o * 0.42, 0.62), p(xTop + o * 0.1, 0.8),
                                p(xTop + dir * 0.4, 0.66), p(xEnd, 0.52), p(xBottom, 1)]
                    paths.append(CordPath(cord: cord, group: g, step: s, rest: [p(xTop, 0)], action: Self.smooth(loop)))
                } else if let owner = step.throughLoopOf {
                    let target = top[owner]! + outward[owner]! * 0.8
                    paths.append(CordPath(cord: cord, group: g, step: s, rest: Self.smooth([p(xTop, 0), p(xTop, 0.72)]),
                                          action: Self.smooth([p(xTop, 0.72), p(target, 0.72), p(xBottom, 1)])))
                } else {
                    paths.append(CordPath(cord: cord, group: g, step: s, rest: Self.smooth([p(xTop, 0), p(xTop, 0.25)]),
                                          action: Self.smooth([p(xTop, 0.25), p(xEnd, 0.75), p(xBottom, 1)])))
                }
            }
        }
        self.paths = paths
        let all = paths.flatMap { $0.rest + $0.action }
        minX = all.map(\.x).min() ?? 0
        maxX = all.map(\.x).max() ?? 1

        // Crossings: every intersection between two cords in a band, resolved from the recipe.
        var marks: [CrossingMark] = [], unexplained: [Point] = []
        for g in groups.indices {
            let inBand = paths.indices.filter { paths[$0].group == g }
            for (ai, a) in inBand.enumerated() {
                for b in inBand[(ai + 1)...] {
                    for hit in Self.intersections(paths[a], paths[b]) {
                        if let mark = Self.resolve(hit, a: a, b: b, paths: paths, recipe: recipe) { marks.append(mark) }
                        else { unexplained.append(hit.point) }
                    }
                }
            }
        }
        // Through-loop crossings alternate under, then over, in the order the moving cord meets the loop.
        self.crossings = Self.alternateThroughLoops(marks, paths: paths, recipe: recipe)
        self.unexplained = unexplained
    }

    /// Fixed cords stay at their starting x; other cords sit in the gaps between them, keeping
    /// the cord nearest each fixed cord in place, so a core never wanders as the working ends move.
    static func positions(_ order: [String], fixed: Set<String>, initial: [String]) -> [String: Double] {
        guard !fixed.isEmpty else { return Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, Double($0)) }) }
        let fixedX = initial.enumerated().filter { fixed.contains($1) }.map { Double($0.offset) }
        var result: [String: Double] = [:]
        var gaps = [[String]](repeating: [], count: fixedX.count + 1)
        var gap = 0
        for cord in order {
            if fixed.contains(cord) { result[cord] = fixedX[gap]; gap += 1 } else { gaps[gap].append(cord) }
        }
        let spacing = 0.55
        for (g, members) in gaps.enumerated() {
            let k = members.count
            for (i, cord) in members.enumerated() {
                if g == 0 { result[cord] = fixedX[0] - 1 - Double(k - 1 - i) * spacing }
                else if g == fixedX.count { result[cord] = fixedX[g - 1] + 1 + Double(i) * spacing }
                else { result[cord] = fixedX[g - 1] + (fixedX[g] - fixedX[g - 1]) * Double(i + 1) / Double(k + 1) }
            }
        }
        return result
    }

    /// Catmull-Rom curve through the points, sampled densely.
    static func smooth(_ points: [Point], samples: Int = 14) -> [Point] {
        guard points.count > 2 else {
            guard points.count == 2 else { return points }
            return (0...samples).map { i in
                let t = Double(i) / Double(samples)
                return Point(points[0].x + (points[1].x - points[0].x) * t, points[0].y + (points[1].y - points[0].y) * t)
            }
        }
        var out: [Point] = [points[0]]
        for i in 0..<(points.count - 1) {
            let p0 = points[max(i - 1, 0)], p1 = points[i], p2 = points[i + 1], p3 = points[min(i + 2, points.count - 1)]
            for s in 1...samples {
                let t = Double(s) / Double(samples), t2 = t * t, t3 = t2 * t
                func f(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
                    0.5 * (2 * b + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (-a + 3 * b - 3 * c + d) * t3)
                }
                out.append(Point(f(p0.x, p1.x, p2.x, p3.x), f(p0.y, p1.y, p2.y, p3.y)))
            }
        }
        return out
    }

    struct Hit { let point: Point; let aPart: CrossingMark.Part; let aArc: Double; let bPart: CrossingMark.Part; let bArc: Double }

    static func arcLengths(_ pts: [Point]) -> [Double] {
        var acc = [0.0]
        for i in 1..<max(pts.count, 1) { acc.append(acc[i - 1] + hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y)) }
        return acc
    }

    static func intersections(_ a: CordPath, _ b: CordPath) -> [Hit] {
        var hits: [Hit] = []
        let partsA: [(CrossingMark.Part, [Point])] = [(.rest, a.rest), (.action, a.action)]
        let partsB: [(CrossingMark.Part, [Point])] = [(.rest, b.rest), (.action, b.action)]
        for (pa, la) in partsA where la.count > 1 {
            let arcA = arcLengths(la)
            for (pb, lb) in partsB where lb.count > 1 {
                let arcB = arcLengths(lb)
                for i in 0..<(la.count - 1) {
                    for j in 0..<(lb.count - 1) {
                        guard let (t, u) = segmentIntersection(la[i], la[i + 1], lb[j], lb[j + 1]) else { continue }
                        let point = Point(la[i].x + (la[i + 1].x - la[i].x) * t, la[i].y + (la[i + 1].y - la[i].y) * t)
                        // Cords meeting end to end at a band edge or where rest becomes action are not crossings.
                        let local = (point.y / bandHeight).truncatingRemainder(dividingBy: 1)
                        if local < 0.02 || local > 0.98 { continue }
                        if hits.contains(where: { hypot($0.point.x - point.x, $0.point.y - point.y) < 0.05 }) { continue }
                        hits.append(Hit(point: point, aPart: pa, aArc: arcA[i] + (arcA[i + 1] - arcA[i]) * t,
                                        bPart: pb, bArc: arcB[j] + (arcB[j + 1] - arcB[j]) * u))
                    }
                }
            }
        }
        return hits
    }

    static func segmentIntersection(_ p: Point, _ p2: Point, _ q: Point, _ q2: Point) -> (Double, Double)? {
        let r = Point(p2.x - p.x, p2.y - p.y), s = Point(q2.x - q.x, q2.y - q.y)
        let denom = r.x * s.y - r.y * s.x
        guard abs(denom) > 1e-12 else { return nil }
        let t = ((q.x - p.x) * s.y - (q.y - p.y) * s.x) / denom
        let u = ((q.x - p.x) * r.y - (q.y - p.y) * r.x) / denom
        return (0...1).contains(t) && (0...1).contains(u) ? (t, u) : nil
    }

    /// The step that explains a crossing: the cord in motion there; if both are, the later move.
    static func resolve(_ hit: Hit, a: Int, b: Int, paths: [CordPath], recipe: WeaveRecipe) -> CrossingMark? {
        let A = paths[a], B = paths[b]
        let aMoving = hit.aPart == .action ? A.step : nil, bMoving = hit.bPart == .action ? B.step : nil
        let moverIsA: Bool
        switch (aMoving, bMoving) {
        case let (sa?, sb?): moverIsA = sa > sb
        case (_?, nil): moverIsA = true
        case (nil, _?): moverIsA = false
        case (nil, nil): return nil
        }
        let (mover, other) = moverIsA ? (A, B) : (B, A)
        let step = recipe.steps[(moverIsA ? aMoving : bMoving)!]
        let moverArc = moverIsA ? hit.aArc : hit.bArc
        let fraction = moverArc / max(arcLengths(mover.action).last ?? 1, 1e-9)
        let otherAppears: Double = {
            let part = moverIsA ? hit.bPart : hit.aPart, arc = moverIsA ? hit.bArc : hit.aArc
            guard part == .action, let s = other.step else { return Double(recipe.steps[groupStart(other.group, paths: paths, recipe: recipe)].index) }
            return Double(s) + arc / max(arcLengths(other.action).last ?? 1, 1e-9)
        }()
        let appears = max(Double(step.index) + fraction, otherAppears)
        func mark(moverOver: Bool) -> CrossingMark {
            let overIsA = moverOver == moverIsA
            return CrossingMark(point: hit.point, over: overIsA ? A.cord : B.cord, under: overIsA ? B.cord : A.cord,
                                overPath: overIsA ? a : b, overPart: overIsA ? hit.aPart : hit.bPart,
                                overArc: overIsA ? hit.aArc : hit.bArc, appearsAt: appears, step: step.index)
        }
        if let crossing = step.crossings.first(where: { $0.cord == other.cord }) { return mark(moverOver: crossing.pass == .over) }
        if step.throughLoopOf == other.cord { return mark(moverOver: false) }  // ordered in alternateThroughLoops
        return nil
    }

    static func groupStart(_ group: Int, paths: [CordPath], recipe: WeaveRecipe) -> Int {
        var g = 0, open = false
        for step in recipe.steps {
            if g == group { return step.index }
            if step.leavesLoop { open = true }
            if step.tighten || !open { g += 1; open = false }
        }
        return 0
    }

    static func alternateThroughLoops(_ marks: [CrossingMark], paths: [CordPath], recipe: WeaveRecipe) -> [CrossingMark] {
        var result = marks
        for step in recipe.steps {
            guard let owner = step.throughLoopOf else { continue }
            let moverPath = paths.firstIndex { $0.step == step.index }!
            let moverArc = arcLengths(paths[moverPath].action)
            // Through-loop crossings of this step, ordered along the moving cord.
            let indices = result.indices.filter { i in
                let m = result[i]
                return m.step == step.index && Set([m.over, m.under]) == Set([step.cord, owner])
            }
            func along(_ m: CrossingMark) -> Double {
                let pts = paths[moverPath].action
                let k = pts.indices.min { hypot(pts[$0].x - m.point.x, pts[$0].y - m.point.y) < hypot(pts[$1].x - m.point.x, pts[$1].y - m.point.y) }!
                return moverArc[k]
            }
            for (n, i) in indices.sorted(by: { along(result[$0]) < along(result[$1]) }).enumerated() {
                let m = result[i]
                let moverOver = !n.isMultiple(of: 2)  // under the near side of the loop, over the far side
                let overCord = moverOver ? step.cord : owner
                let overPath = moverOver ? moverPath : paths.indices.first { paths[$0].group == paths[moverPath].group && paths[$0].cord == owner }!
                let part: CrossingMark.Part = moverOver ? .action : (paths[overPath].action.isEmpty ? .rest : .action)
                let pts = part == .action ? paths[overPath].action : paths[overPath].rest
                let arcs = arcLengths(pts)
                let k = pts.indices.min { hypot(pts[$0].x - m.point.x, pts[$0].y - m.point.y) < hypot(pts[$1].x - m.point.x, pts[$1].y - m.point.y) }!
                result[i] = CrossingMark(point: m.point, over: overCord, under: moverOver ? owner : step.cord, overPath: overPath,
                                         overPart: part, overArc: arcs[k], appearsAt: m.appearsAt, step: m.step)
            }
        }
        return result
    }
}
