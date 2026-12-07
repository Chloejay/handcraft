import Foundation
import ImageIO
import CraftKnowledge
import CraftAgent
import CraftVideo

// Runs the craft agent on an observation and prints its reasoning, assessment and plan.
// With --image, colours come from the photo; with --video, the guide video is written.
// Usage: swift run morrow-agent <observation.json> [--image photo.png] [--video guide.mp4]
var arguments = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let i = arguments.firstIndex(of: name), i + 1 < arguments.count else { return nil }
    defer { arguments.removeSubrange(i...(i + 1)) }
    return arguments[i + 1]
}
let imagePath = option("--image"), videoPath = option("--video")
guard arguments.count == 1 else {
    FileHandle.standardError.write(Data("usage: morrow-agent <observation.json> [--image photo] [--video out.mp4]\n".utf8))
    exit(2)
}
do {
    var observation = try JSONDecoder().decode(Observation.self, from: Data(contentsOf: URL(fileURLWithPath: arguments[0])))
    var photo: CGImage?
    if let imagePath {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: imagePath) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw CocoaError(.fileReadCorruptFile) }
        photo = image
        let palette = PaletteExtractor.extract(from: image)
        print("Palette from photo: " + palette.map { "\($0.colour.hex) \(Int($0.share * 100))%" }.joined(separator: ", "))
        observation = observation.with(colours: palette.map(\.colour.hex))
    }
    let result = CraftAgent(knowledge: try KnowledgeBase.bundled()).run(observation)
    print(result.report)
    if let videoPath {
        guard let storyboard = GuideStoryboard(result: result) else { print("\nNo video: the agent did not decide to act."); exit(1) }
        let renderer = GuideRenderer(storyboard: storyboard, photo: photo)
        try await GuideVideoWriter.write(renderer, to: URL(fileURLWithPath: videoPath))
        print("\nWrote \(videoPath) (\(Int(renderer.duration)) s).")
    }
} catch {
    FileHandle.standardError.write(Data("morrow-agent: \(error)\n".utf8))
    exit(1)
}
