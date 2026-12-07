import SwiftUI
import PhotosUI
import AVKit
import CraftKnowledge
import CraftAgent
import CraftVideo

/// Upload a photo of a finished piece → colours read from the photo → the person confirms what
/// they see → the agent reasons over Morrow's knowledge → a guide video made from its plan.
/// There is no vision model yet, so the features come from the person, not from the image.
struct PhotoGuideView: View {
    private let agent = (try? KnowledgeBase.bundled()).map { CraftAgent(knowledge: $0) }
    @State private var item: PhotosPickerItem?
    @State private var photo: CGImage?
    @State private var palette: [PaletteExtractor.Swatch] = []
    @State private var seen: Set<String> = []
    @State private var bumps = 8
    @State private var result: AgentResult?
    @State private var making: Double?
    @State private var video: URL?
    @State private var failure: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                PhotosPicker(selection: $item, matching: .images) {
                    Label(photo == nil ? "Choose a photo" : "Choose another photo", systemImage: "photo.on.rectangle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                if let photo { photoCard(photo) }
                if photo != nil, let agent { observeCard(agent) }
                if let result { resultCard(result) }
                if let failure { Text(failure).font(.callout).foregroundStyle(.red) }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 28)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.parchment.ignoresSafeArea())
        .preferredColorScheme(.light)
        .tint(Palette.forest)
        .onChange(of: item) { _, newItem in Task { await load(newItem) } }
        #if DEBUG
        .task { await debugLaunch() }
        #endif
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Overline("Morrow  ·  From a photo")
            Text("Make it from a photo").font(.serif(.largeTitle)).foregroundStyle(Palette.forest)
            Text("Show Morrow a finished piece. It works out how it is made from what it knows, tells you what it is unsure of, and makes a step-by-step guide video.")
                .font(.callout).foregroundStyle(Palette.sepia)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func photoCard(_ photo: CGImage) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Image(decorative: photo, scale: 1)
                    .resizable().scaledToFit()
                    .frame(maxHeight: 280).frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityLabel("Your photo")
                Overline("Colours found in your photo")
                if palette.isEmpty {
                    Text("No clear cord colours found. Try a photo on a plain background.").font(.callout).foregroundStyle(Palette.sepia)
                } else {
                    HStack(spacing: 12) {
                        ForEach(palette, id: \.colour.hex) { swatch in
                            VStack(spacing: 4) {
                                Circle().fill(Color(swatch.colour)).frame(width: 40, height: 40)
                                    .overlay(Circle().strokeBorder(Palette.hairline))
                                Text("\(Int(swatch.share * 100))%").font(.caption2).foregroundStyle(Palette.sepia)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Colour \(swatch.colour.hex), \(Int(swatch.share * 100)) percent")
                        }
                    }
                }
            }
        }
    }

    private func observeCard(_ agent: CraftAgent) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Overline("What do you see?")
                Text("Tick what is true for the piece in your photo.").font(.callout).foregroundStyle(Palette.sepia)
                ForEach(Region.allCases, id: \.self) { region in
                    Text(region.title).font(.headline).foregroundStyle(Palette.forest).padding(.top, 4)
                    ForEach(agent.features(for: region), id: \.id) { feature in
                        Toggle(feature.meaning, isOn: Binding(
                            get: { seen.contains(feature.id) },
                            set: { if $0 { seen.insert(feature.id) } else { seen.remove(feature.id) } }))
                        .font(.callout)
                    }
                }
                Stepper("Bumps along one side: \(bumps)", value: $bumps, in: 1...40).font(.callout)
                Button { reason(agent) } label: {
                    Label("Work out how to make it", systemImage: "sparkles").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(seen.isEmpty)
            }
        }
    }

    private func resultCard(_ result: AgentResult) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Overline("Morrow's reasoning")
                Text(result.assessment.decision.headline).font(.serif(.title2)).foregroundStyle(Palette.forest)
                if let plan = result.plan {
                    ForEach(Array(plan.enumerated()), id: \.offset) { n, step in
                        Label(step.summary, systemImage: step.symbol).font(.callout)
                    }
                    if !result.cordColours.isEmpty {
                        HStack(spacing: 10) {
                            ForEach(result.cordColours.sorted { $0.key < $1.key }, id: \.key) { cord, colour in
                                HStack(spacing: 4) { Circle().fill(Color(colour)).frame(width: 18, height: 18); Text(cord).font(.caption.bold()) }
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                ForEach(result.assessment.questions, id: \.self) { Label($0, systemImage: "questionmark.circle").font(.callout) }
                DisclosureGroup("What Morrow is unsure of (\(result.assessment.assumptions.count + result.assessment.limitations.count))") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(result.assessment.assumptions + result.assessment.limitations, id: \.self) {
                            Text("• " + $0).font(.footnote).foregroundStyle(Palette.sepia).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.callout)
                if result.plan != nil { videoSection(result) }
            }
        }
    }

    @ViewBuilder private func videoSection(_ result: AgentResult) -> some View {
        if let video {
            VideoPlayer(player: AVPlayer(url: video))
                .aspectRatio(9 / 16, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityLabel("Guide video")
            ShareLink(item: video) { Label("Save or share the video", systemImage: "square.and.arrow.up") }
        } else if let making {
            ProgressView(value: making) { Text("Making your guide video…").font(.callout) }
        } else {
            Button { Task { await makeVideo(result) } } label: {
                Label("Make my guide video", systemImage: "film").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    // MARK: Actions

    private func load(_ item: PhotosPickerItem?) async {
        guard let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
        use(image)
    }

    /// Draws the photo upright and at most 1024 px, then reads its colours on the device.
    private func use(_ image: UIImage) {
        let scale = min(1, 1024 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let upright = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        photo = upright.cgImage
        palette = upright.cgImage.map { PaletteExtractor.extract(from: $0) } ?? []
        result = nil; video = nil; making = nil; failure = nil
    }

    private func reason(_ agent: CraftAgent) {
        let features = Region.allCases.flatMap { region in
            agent.features(for: region).filter { seen.contains($0.id) }.map { ObservedFeature(feature: $0.id, region: region, confidence: 0.9) }
        }
        let observation = Observation(source: .userConfirmed, provenanceVerified: false, features: features,
                                      colours: palette.map(\.colour.hex), repeatUnits: Estimate(value: bumps, confidence: 0.8), notes: nil)
        result = agent.run(observation)
        video = nil; making = nil
    }

    private func makeVideo(_ result: AgentResult) async {
        guard let storyboard = GuideStoryboard(result: result) else { return }
        making = 0
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Morrow guide.mp4")
        do {
            try await GuideVideoWriter.write(GuideRenderer(storyboard: storyboard, photo: photo), to: url) { p in
                Task { @MainActor in making = p }
            }
            video = url
        } catch {
            failure = "The video could not be made: \(error.localizedDescription)"
        }
        making = nil
    }

    #if DEBUG
    /// For repeatable simulator review: `-guidePhoto <path> -guideFeatures a,b,c -guideRun YES -guideVideo YES`.
    private func debugLaunch() async {
        let defaults = UserDefaults.standard
        guard photo == nil, let path = defaults.string(forKey: "guidePhoto"), let image = UIImage(contentsOfFile: path) else { return }
        use(image)
        seen = Set((defaults.string(forKey: "guideFeatures") ?? "").split(separator: ",").map(String.init))
        if defaults.integer(forKey: "guideBumps") > 0 { bumps = defaults.integer(forKey: "guideBumps") }
        if defaults.bool(forKey: "guideRun"), let agent { reason(agent) }
        if defaults.bool(forKey: "guideVideo"), let result { await makeVideo(result) }
    }
    #endif
}

private extension Region {
    var title: LocalizedStringKey {
        switch self {
        case .start: "Near the ring"
        case .body: "The main body"
        case .end: "At the end"
        }
    }
}

private extension Decision {
    var headline: LocalizedStringKey {
        switch self {
        case .proceed: "I know how this is made."
        case .proceedWithLimitations: "I can guide you, with some limits."
        case .askUser: "Two techniques fit. Which is it?"
        case .decline: "I don't know this technique yet."
        }
    }
}

private extension PlanStep {
    var summary: String {
        switch self {
        case .gather(let parts): "Gather \(parts.count) materials"
        case .manual(_, _, let title, _): title
        case .weave(let title, let recipe): "\(title) × \(recipe.repeats) (\(recipe.steps.count) moves)"
        case .unsupported(_, let title): "\(title): can't teach this yet"
        }
    }
    var symbol: String {
        switch self {
        case .gather: "basket"
        case .manual: "hand.point.up.left"
        case .weave: "film"
        case .unsupported: "exclamationmark.triangle"
        }
    }
}

private extension Color {
    init(_ c: RGB) { self.init(red: c.r, green: c.g, blue: c.b) }
}
