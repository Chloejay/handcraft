import SwiftUI

private let ink = Color(red: 0.20, green: 0.30, blue: 0.25)
private let paper = Color(red: 0.97, green: 0.95, blue: 0.90)
private let muted = Color(red: 0.42, green: 0.38, blue: 0.32)
private let swatches: [Color] = [Color(red: 0.47,green: 0.17,blue: 0.25), ink, Color(red: 0.57,green: 0.69,blue: 0.77), Color(red: 0.72,green: 0.58,blue: 0.38)]

struct StudioView: View {
    // The built-in fixture has a known valid count. Imported recipes must be validated before rendering.
    private let recipe = try! CraftRecipe.flatBraid(count: 6)
    @State private var progress = 0.0
    @State private var colors = [swatches[2], swatches[0], swatches[1]]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("M O R R O W   /   S T U D I O").font(.caption2.weight(.semibold)).tracking(2).foregroundStyle(muted)
                    Text("The art of making.").font(.system(size: 38, design: .serif)).foregroundStyle(ink)
                    Text("CRAFT STUDY 001  ·  ROPE").font(.caption.weight(.semibold)).tracking(1).foregroundStyle(muted)
                    Text(recipe.title).font(.system(size: 27, design: .serif)).foregroundStyle(ink)
                    BraidCanvas(recipe: recipe, colors: colors, progress: progress)
                        .frame(height: 310).padding(10).background(.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 18))
                        .accessibilityLabel("Diagram of the three-strand braid, completed crossings \(Int(progress)) of \(recipe.crossings.count)")
                    Text("\(Int(progress)) / \(recipe.crossings.count) crossings").font(.caption.monospacedDigit()).foregroundStyle(muted)
                    Slider(value: $progress, in: 0...Double(recipe.crossings.count)).tint(ink).accessibilityLabel("Braid progress")
                    Text(progress >= Double(recipe.crossings.count) ? "Sequence complete." : (recipe.instruction(at: Int(progress)) ?? ""))
                        .font(.body).foregroundStyle(ink).frame(minHeight: 50, alignment: .leading)
                    HStack {
                        Button("Previous") { move(to: max(0, ceil(progress) - 1)) }.disabled(progress == 0)
                        Spacer()
                        Button("Next crossing") { move(to: min(Double(recipe.crossings.count), floor(progress) + 1)) }.disabled(progress >= Double(recipe.crossings.count))
                    }.buttonStyle(.borderedProminent).tint(ink)
                    Text("Your palette").font(.system(size: 24, design: .serif)).foregroundStyle(ink)
                    ForEach(0..<3, id: \.self) { i in
                        HStack(spacing: 14) {
                            Text("Strand \(Strand.allCases[i].rawValue.uppercased())").foregroundStyle(ink)
                            Spacer()
                            ForEach(0..<swatches.count, id: \.self) { j in
                                Button { colors[i] = swatches[j] } label: {
                                    Circle().fill(swatches[j]).frame(width: 32, height: 32)
                                        .overlay { if colors[i] == swatches[j] { Image(systemName: "checkmark").foregroundStyle(.white).font(.caption.bold()) } }
                                        .frame(minWidth: 44, minHeight: 44)
                                }.accessibilityLabel(["Burgundy", "Forest green", "Coastal blue", "Ochre"][j]).accessibilityAddTraits(colors[i] == swatches[j] ? .isSelected : [])
                            }
                        }
                    }
                    Text("Prototype · Diagram models crossing order only. Not a complete or physically validated accessory tutorial. No load-bearing applications.").font(.footnote).foregroundStyle(muted)
                }.padding(24)
            }.background(paper).navigationBarHidden(true)
        }.preferredColorScheme(.light)
    }
    private func move(to value: Double) {
        if reduceMotion { progress = value } else { withAnimation(.easeInOut(duration: 0.65)) { progress = value } }
    }
}

// Draw an abstract braid timeline, not a simulation of hands, tension or rope physics.
private struct BraidCanvas: View, Animatable {
    let recipe: CraftRecipe
    let colors: [Color]
    var progress: Double
    var animatableData: Double { get { progress } set { progress = newValue } }
    var body: some View {
        Canvas { context, size in
            let xs = [size.width * 0.27, size.width * 0.5, size.width * 0.73]
            let top = 33.0
            let row = (size.height - top - 27) / Double(recipe.crossings.count)
            func color(_ strand: Strand) -> Color { colors[Strand.allCases.firstIndex(of: strand) ?? 0] }
            func line(_ p: Path, _ c: Color, _ ctx: GraphicsContext) {
                ctx.stroke(p, with: .color(muted.opacity(0.2)), style: StrokeStyle(lineWidth: 12, lineCap: .round))
                ctx.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: 9, lineCap: .round))
            }
            for i in 0..<3 {
                context.draw(Text(recipe.initial[i].rawValue.uppercased()).font(.caption.bold()).foregroundStyle(ink), at: CGPoint(x: xs[i], y: 12))
                var p = Path(); p.move(to: CGPoint(x: xs[i], y: 23)); p.addLine(to: CGPoint(x: xs[i], y: top)); line(p,color(recipe.initial[i]),context)
            }
            for (i, op) in recipe.crossings.enumerated() {
                let fraction = min(1.0, max(0.0, progress - Double(i)))
                guard fraction > 0 else { break }
                let y = top + Double(i) * row
                // Draw the crossing strand last, with a paper-coloured gap beneath it.
                let order = op.before.filter { $0 != op.over } + [op.over]
                for strand in order {
                    guard let from = op.before.firstIndex(of: strand), let to = op.after.firstIndex(of: strand) else { continue }
                    let x0 = xs[from], x1 = xs[to]
                    var path = Path(); path.move(to: CGPoint(x:x0,y:y))
                    for n in 1...max(1, Int(ceil(fraction * 32))) {
                        let t = min(fraction, Double(n) / 32)
                        let eased = t*t*(3-2*t)
                        path.addLine(to: CGPoint(x: x0 + (x1-x0)*eased, y: y+row*t))
                    }
                    if strand == op.over && from != to { context.stroke(path, with: .color(Color.white), style: StrokeStyle(lineWidth: 15,lineCap: .round)) }
                    line(path,color(strand),context)
                }
            }
            // Current endpoints, extending the timeline with visible free tails.
            let complete = min(recipe.crossings.count, max(0, Int(floor(progress))))
            let state = complete == 0 ? recipe.initial : recipe.crossings[complete-1].after
            let fraction = progress - Double(complete)
            for (i,strand) in state.enumerated() {
                var x = xs[i]
                if complete < recipe.crossings.count, fraction > 0, let target = recipe.crossings[complete].after.firstIndex(of: strand) {
                    let eased = fraction*fraction*(3-2*fraction); x += (xs[target]-x)*eased
                }
                let y = top + row * progress
                var p = Path(); p.move(to: CGPoint(x:x,y:y)); p.addLine(to: CGPoint(x:x,y:y+15)); line(p,color(strand),context)
            }
        }
    }
}
