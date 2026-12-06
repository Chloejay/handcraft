import SwiftUI
import CraftCore
import CraftRendering

enum Pace: String, CaseIterable, Identifiable {
    case slow = "Slow", steady = "Steady", brisk = "Brisk"
    var id: Self { self }
    /// Seconds to draw one crossing, then seconds to hold on the result.
    var seconds: Double { switch self { case .slow: 2.6; case .steady: 1.6; case .brisk: 0.9 } }
    var hold: Double { switch self { case .slow: 0.9; case .steady: 0.6; case .brisk: 0.3 } }
}

struct StudioView: View {
    // The built-in study uses a supported count, so compilation cannot fail; any failure is a programming error.
    private let scene = BraidScene(recipe: try! FlatBraidCompiler.compile(FlatBraidParameters(crossings: 6)))
    #if DEBUG
    // Launch with `-progress 1.5` to open at an exact fractional crossing for repeatable screenshot review.
    @State private var progress = UserDefaults.standard.double(forKey: "progress")
    #else
    @State private var progress = 0.0
    #endif
    @State private var isPlaying = false
    @State private var pace = Pace.steady
    @State private var repeats = false
    @State private var colors: [Strand: CordColor] = [.a: CordColor.all[3], .b: CordColor.all[0], .c: CordColor.all[2]]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var recipe: CraftRecipe { scene.recipe }
    private var count: Int { recipe.operations.count }
    private var completed: Int { min(Int(progress.rounded(.down)), count) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                diagram
                stepCard
                transport
                palette
                verification
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 28)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 0).background(Palette.parchment) }
        .background(Palette.parchment.ignoresSafeArea())
        .preferredColorScheme(.light)
        .tint(Palette.forest)
        .task(id: isPlaying) { if isPlaying { await play() } }
        .sensoryFeedback(.selection, trigger: completed)
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Overline("Morrow  ·  Craft study 001")
            Text(recipe.title).font(.serif(.largeTitle)).foregroundStyle(Palette.forest)
            Text("A study in crossing order. Follow each strand as it passes over the centre, one crossing at a time.")
                .font(.callout).foregroundStyle(Palette.sepia)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { statusPills }
                VStack(alignment: .leading, spacing: 8) { statusPills }
            }
            .padding(.top, 4)
        }
    }

    @ViewBuilder private var statusPills: some View {
        StatusPill(symbol: "checkmark.seal", text: "Sequence checked", color: Palette.forest)
        StatusPill(symbol: "hand.raised", text: physicalStatus, color: Palette.cognac)
    }

    private var physicalStatus: String {
        if case .reviewed = recipe.physicalValidation { return "Reviewed with real cord" }
        return "Not yet tested with real cord"
    }

    private var diagram: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Overline("Schematic")
                Spacer()
                Text("Crossing order, not hand motion").font(.caption).foregroundStyle(Palette.sepia)
            }
            .accessibilityElement(children: .combine)
            BraidCanvas(scene: scene, colors: colors, progress: progress)
                .frame(height: 400)
                .padding(.vertical, 8)
                .background(Palette.vellum, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                .accessibilityElement()
                .accessibilityLabel("Schematic braid diagram")
                .accessibilityValue("\(completed) of \(count) crossings complete. \(recipe.arrangement(afterCompleting: completed).spokenDescription).")
        }
    }

    private var stepCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                if completed < count {
                    let op = recipe.operations[completed]
                    Overline("Crossing \(completed + 1) of \(count)")
                    Text(op.instruction).font(.serif(.title3)).foregroundStyle(Palette.forest)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        ArrangementView(arrangement: op.pre, colors: colors, highlight: [op.over, op.under])
                        Image(systemName: "arrow.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.sepia)
                            .accessibilityHidden(true)
                        ArrangementView(arrangement: op.post, colors: colors, highlight: [op.over, op.under])
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Before: \(op.pre.spokenDescription). After: \(op.post.spokenDescription).")
                } else {
                    Overline("Sequence complete")
                    Text(completionText).font(.serif(.title3)).foregroundStyle(Palette.forest)
                        .fixedSize(horizontal: false, vertical: true)
                    ArrangementView(arrangement: recipe.arrangement(afterCompleting: count), colors: colors, highlight: [])
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(recipe.arrangement(afterCompleting: count).spokenDescription)
                }
            }
        }
    }

    private var completionText: String {
        let returned = recipe.arrangement(afterCompleting: count) == recipe.initial
        return "All \(count) crossings drawn." + (returned ? " Every strand is back in its starting lane, so the pattern repeats from here." : "")
    }

    private var transport: some View {
        VStack(spacing: 14) {
            Slider(value: $progress, in: 0...Double(count)) { editing in
                if editing { isPlaying = false }
            }
            .accessibilityLabel("Seek")
            .accessibilityValue("\(completed) of \(count) crossings complete")

            HStack {
                Text("\(completed) / \(count)").font(.footnote.monospacedDigit()).foregroundStyle(Palette.sepia)
                    .accessibilityHidden(true)
                Spacer()
                Button { step(to: (progress.rounded(.up)) - 1) } label: { Image(systemName: "backward.end.fill") }
                    .buttonStyle(TransportButtonStyle())
                    .disabled(progress <= 0)
                    .accessibilityLabel("Previous crossing")
                Button { isPlaying.toggle() } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .frame(width: 64, height: 64)
                        .foregroundStyle(Palette.vellum)
                        .background(Palette.forest, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "Pause" : "Play")
                Button { step(to: progress.rounded(.down) + 1) } label: { Image(systemName: "forward.end.fill") }
                    .buttonStyle(TransportButtonStyle())
                    .disabled(progress >= Double(count))
                    .accessibilityLabel("Next crossing")
                Spacer()
                Button { repeats.toggle() } label: { Image(systemName: "repeat") }
                    .buttonStyle(TransportButtonStyle(selected: repeats))
                    .accessibilityLabel("Repeat")
                    .accessibilityAddTraits(repeats ? .isSelected : [])
            }

            Picker("Pace", selection: $pace) {
                ForEach(Pace.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }

    private var palette: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your palette").font(.serif(.title2)).foregroundStyle(Palette.forest)
            Text("Each strand keeps its own colour. Choosing a colour another strand is using swaps the two.")
                .font(.footnote).foregroundStyle(Palette.sepia).fixedSize(horizontal: false, vertical: true)
            ForEach(Strand.allCases, id: \.self) { strand in
                HStack(spacing: 6) {
                    Text("Strand \(strand.label)").font(.body).foregroundStyle(Palette.forest)
                    Spacer()
                    ForEach(CordColor.all) { cord in
                        Button { choose(cord, for: strand) } label: {
                            Circle().fill(cord.base)
                                .overlay(Circle().strokeBorder(cord.shade, lineWidth: 1.5))
                                .overlay { if colors[strand] == cord { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                                .frame(width: 30, height: 30)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(cord.name) for strand \(strand.label)")
                        .accessibilityAddTraits(colors[strand] == cord ? .isSelected : [])
                    }
                }
            }
        }
    }

    private var verification: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Overline("What has been verified")
                Label {
                    Text("**Checked by computer.** Every crossing follows from the one before, each strand keeps its identity, and the words and diagram come from the same crossing record.")
                } icon: { Image(systemName: "checkmark.seal").foregroundStyle(Palette.forest) }
                Label {
                    Text("**Not yet checked with real cord.** This sequence has not been reproduced and reviewed by a craft instructor. The diagram shows crossing order only, not hand movement, tension, cord length or finishing.")
                } icon: { Image(systemName: "hand.raised").foregroundStyle(Palette.cognac) }
                Text("Not for load-bearing use.").font(.footnote.weight(.semibold)).foregroundStyle(Palette.sepia)
            }
            .font(.footnote)
            .foregroundStyle(Palette.forest)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Actions

    private func choose(_ cord: CordColor, for strand: Strand) {
        if let other = colors.first(where: { $0.value == cord && $0.key != strand })?.key { colors[other] = colors[strand] }
        colors[strand] = cord
    }

    private func step(to value: Double) {
        isPlaying = false
        let target = min(max(value, 0), Double(count))
        if reduceMotion { progress = target } else { withAnimation(.easeInOut(duration: 0.7)) { progress = target } }
    }

    /// Advances one crossing at a time at the chosen pace. With Reduce Motion, steps change without animation.
    private func play() async {
        if progress >= Double(count) { progress = 0 }
        while !Task.isCancelled {
            let target = progress.rounded(.down) + 1
            let duration = pace.seconds * (target - progress)
            if reduceMotion { progress = target } else { withAnimation(.linear(duration: duration)) { progress = target } }
            try? await Task.sleep(for: .seconds(duration + pace.hold))
            guard !Task.isCancelled else { return }
            if progress >= Double(count) {
                guard repeats else { isPlaying = false; return }
                progress = 0
                try? await Task.sleep(for: .seconds(pace.hold))
            }
        }
    }
}

struct StatusPill: View {
    let symbol: String
    let text: String
    let color: Color
    var body: some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(color.opacity(0.08), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.25)))
    }
}

struct ArrangementView: View {
    let arrangement: Arrangement
    let colors: [Strand: CordColor]
    let highlight: Set<Strand>
    var body: some View {
        HStack(spacing: 6) {
            ForEach(Lane.allCases, id: \.self) { lane in
                let strand = arrangement[lane]
                VStack(spacing: 3) {
                    Text(strand.label).font(.subheadline.weight(.bold)).foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(colors[strand]!.base, in: Circle())
                        .overlay(Circle().strokeBorder(colors[strand]!.shade, lineWidth: 1.5))
                        .opacity(highlight.isEmpty || highlight.contains(strand) ? 1 : 0.45)
                    Text(lane.name.uppercased()).font(.caption2.weight(.semibold)).tracking(0.8).foregroundStyle(Palette.sepia)
                }
            }
        }
    }
}

struct TransportButtonStyle: ButtonStyle {
    var selected = false
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3)
            .foregroundStyle(selected ? Palette.vellum : Palette.forest)
            .frame(width: 48, height: 48)
            .background(selected ? Palette.forest : Palette.vellum, in: Circle())
            .overlay(Circle().strokeBorder(Palette.hairline))
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.35)
    }
}
