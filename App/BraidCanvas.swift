import SwiftUI
import CraftCore
import CraftRendering

/// Draws a `BraidFrame` from `BraidScene`. All geometry and over/under order come from the scene;
/// this view only maps lane units to points and styles the cord. It is a schematic, not physical motion.
struct BraidCanvas: View, Animatable {
    let scene: BraidScene
    let colors: [Strand: CordColor]
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let frame = scene.frame(at: progress)
            let n = Double(scene.recipe.operations.count)
            let gutter = 34.0
            let laneGap = min((size.width - gutter - 24) / 3, 92)
            let left = gutter + (size.width - gutter - laneGap * 2) / 2
            let top = 22.0, bottom = 34.0
            let row = (size.height - top - bottom) / (n + BraidScene.leadLength + BraidScene.tailLength)
            let cord = min(row * 0.34, laneGap * 0.2, 15)
            func point(_ p: ScenePoint) -> CGPoint {
                CGPoint(x: left + p.x * laneGap, y: top + (p.y + BraidScene.leadLength) * row)
            }
            func path(_ points: [ScenePoint]) -> Path {
                var path = Path()
                path.addLines(points.map(point))
                return path
            }

            // Lane guides and step numbers.
            for lane in 0..<3 {
                var guide = Path()
                guide.move(to: point(ScenePoint(x: Double(lane), y: 0)))
                guide.addLine(to: point(ScenePoint(x: Double(lane), y: n + BraidScene.tailLength)))
                context.stroke(guide, with: .color(Palette.hairline), style: StrokeStyle(lineWidth: 1, dash: [2, 5]))
            }
            for i in 0..<Int(n) {
                let current = frame.currentOperation == i
                let label = Text("\(i + 1)").font(.caption2.monospacedDigit().weight(current ? .bold : .regular))
                    .foregroundStyle(current ? Palette.forest : Palette.sepia.opacity(0.6))
                context.draw(label, at: CGPoint(x: gutter / 2, y: point(ScenePoint(x: 0, y: Double(i) + 0.5)).y))
            }
            if let current = frame.currentOperation {
                let c = point(scene.crossingPoint(ofOperation: current))
                let ring = Path(ellipseIn: CGRect(x: c.x - cord * 1.7, y: c.y - cord * 1.7, width: cord * 3.4, height: cord * 3.4))
                context.stroke(ring, with: .color(Palette.cognac.opacity(0.55)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }

            // The path still to come, faint, so learners see where each strand is heading.
            for segment in scene.guide {
                let color = colors[segment.strand]!.base.opacity(0.28)
                context.stroke(path(segment.points), with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 4]))
            }

            // Cord, back to front exactly as the scene orders it. An overpass restrokes part of a strand
            // with the same texture phase, after a gap that shows the strand beneath passing under it.
            var drawn: [Strand: [CGPoint]] = [:]
            for segment in frame.segments {
                let color = colors[segment.strand]!
                let p = path(segment.points)
                var phase = 0.0
                if segment.role == .strand {
                    drawn[segment.strand] = segment.points.map(point)
                } else if let full = drawn[segment.strand], let start = full.firstIndex(of: point(segment.points[0])) {
                    phase = zip(full[..<start], full[1...start]).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
                    context.stroke(p, with: .color(Palette.vellum), style: StrokeStyle(lineWidth: cord + 7))
                }
                let cap: CGLineCap = segment.role == .strand ? .round : .butt
                context.stroke(p, with: .color(color.shade), style: StrokeStyle(lineWidth: cord, lineCap: cap, lineJoin: .round))
                context.stroke(p, with: .color(color.base), style: StrokeStyle(lineWidth: cord - 2.5, lineCap: cap, lineJoin: .round))
                context.stroke(p, with: .color(color.shade.opacity(0.45)), style: StrokeStyle(lineWidth: cord - 3, dash: [1.5, 3.5], dashPhase: phase))
                context.stroke(p, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: max(1, cord * 0.18), lineCap: cap, lineJoin: .round))
            }

            // Anchor: where the strands are held together. How they are secured is not specified.
            let a0 = point(ScenePoint(x: -0.25, y: -BraidScene.leadLength)), a1 = point(ScenePoint(x: 2.25, y: -BraidScene.leadLength))
            let bar = Path(roundedRect: CGRect(x: a0.x, y: a0.y - cord / 2 - 3, width: a1.x - a0.x, height: cord + 6), cornerRadius: cord / 2 + 3)
            context.fill(bar, with: .color(Palette.cognac))
            context.stroke(bar, with: .color(Palette.sepia.opacity(0.5)), lineWidth: 1)

            // Strand identity at each free end, independent of colour.
            for segment in frame.segments where segment.role == .strand {
                let end = point(segment.points.last!)
                let badge = Path(ellipseIn: CGRect(x: end.x - 10, y: end.y + 2, width: 20, height: 20))
                context.fill(badge, with: .color(Palette.vellum))
                context.stroke(badge, with: .color(colors[segment.strand]!.shade), lineWidth: 1.5)
                context.draw(Text(segment.strand.label).font(.caption2.weight(.bold)).foregroundStyle(Palette.forest),
                             at: CGPoint(x: end.x, y: end.y + 12))
            }
        }
    }
}
