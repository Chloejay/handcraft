import Foundation
import CraftKnowledge

// Generative video sits behind this boundary. The craft domain says what must happen
// (`ProceduralOperation`), a provider decides how it looks, and `ClipVerifier` judges whether
// the result still shows the operation. No provider is named outside an adapter.

public enum Strategy: String, Codable, CaseIterable, Sendable {
    case textToVideo, imageToVideo, firstLastFrame, referenceVideo, motionGuided, verifiedClip
}

public struct ProviderCapabilities: Codable, Equatable, Sendable {
    public let strategies: Set<Strategy>
    public let maxSeconds: Double
    public let nativeAudio: Bool
    /// Nil when the provider publishes no per-second price.
    public let usdPerSecond: Double?
    public init(strategies: Set<Strategy>, maxSeconds: Double, nativeAudio: Bool, usdPerSecond: Double?) {
        self.strategies = strategies; self.maxSeconds = maxSeconds; self.nativeAudio = nativeAudio; self.usdPerSecond = usdPerSecond
    }
}

/// Real material appearance, from the user's photos or kit references.
public struct MaterialSpec: Codable, Equatable, Sendable {
    public let strandColours: [String: String]
    public let referenceImages: [URL]
    public let setting: String
    public init(strandColours: [String: String], referenceImages: [URL], setting: String) {
        self.strandColours = strandColours; self.referenceImages = referenceImages; self.setting = setting
    }
}

public struct ClipRequest: Codable, Equatable, Sendable {
    public let operations: [String]
    public let strategy: Strategy
    public let prompt: String
    public let negativePrompt: String
    public let referenceImages: [URL]
    public let referenceVideo: URL?
    public let seconds: Double
}

public enum JobState: Codable, Equatable, Sendable {
    case queued, running
    case succeeded(URL)
    case failed(String)
    case cancelled
}

/// One adapter per real provider. Jobs are asynchronous: submit, then poll.
public protocol VideoProvider: Sendable {
    var name: String { get }
    var capabilities: ProviderCapabilities { get }
    func submit(_ request: ClipRequest) async throws -> String
    func state(of job: String) async throws -> JobState
    func cancel(_ job: String) async throws
}

/// Writes the clip request from the operations alone, so the prompt can never describe a move
/// the recipe does not contain. Strand names come from roles and colours, not free text.
public enum ClipPlanner {
    public static func request(for ops: [ProceduralOperation], recipe: WeaveRecipe, materials: MaterialSpec,
                               strategy: Strategy, referenceVideo: URL? = nil) -> ClipRequest {
        func isCore(_ cord: String) -> Bool { recipe.fixedRoles.contains(recipe.cords.first { $0.id == cord }?.role ?? "") }
        func colour(_ cord: String) -> String { materials.strandColours[cord].map { $0 + " " } ?? "" }
        var order = recipe.cords.map(\.id)
        // Working strands are named by the side they are on now, as a person watching would.
        func name(_ cord: String) -> String {
            if isCore(cord) { return "the \(colour(cord))core strand" }
            let side = (order.firstIndex(of: cord) ?? 0) < order.count / 2 ? "left" : "right"
            return "the \(colour(cord))working strand on the \(side)"
        }
        func list(_ cords: [String]) -> String {
            if cords.count == 2, cords.allSatisfy(isCore), colour(cords[0]) == colour(cords[1]) { return "both \(colour(cords[0]))core strands" }
            return cords.map(name).joined(separator: " and ")
        }
        var lines: [String] = []
        for op in ops {
            order = op.pre
            let hand = op.hands.first.map { "The \($0.hand.rawValue) hand" } ?? "Both hands"
            switch op.action {
            case .establish:
                lines.append("Four strands hang straight down from a brass ring held on a wooden weaving jig: \(list(op.pre)). The core strands stay still for the whole clip.")
            case .crossFront:
                lines.append("\(hand) carries \(name(op.activeStrands[0])) across the front of \(list(op.crossings.map(\.cord))), leaving an open loop on its starting side.")
            case .passOver:
                lines.append("\(hand) lays \(name(op.activeStrands[0])) over the end of \(name(op.activeStrands[1])).")
            case .crossBehind:
                lines.append("\(hand) passes \(name(op.activeStrands[0])) behind \(list(op.crossings.map(\.cord))).")
            case .threadThroughLoop:
                lines.append("\(hand) brings \(name(op.activeStrands[0])) forward and up through the loop made by \(name(op.throughLoopOf ?? "")).")
            case .tighten:
                lines.append("Both hands pull the two working strands outward evenly until the knot sits snugly on the core strands.")
            }
        }
        let prompt = """
        Photorealistic overhead video, fixed camera, \(materials.setting). Real human hands tie one square knot (macrame) step by step, slowly and continuously, every strand always visible.
        \(lines.joined(separator: "\n"))
        """
        let negative = "text, subtitles, captions, extra strands, strands passing through each other, strands changing colour, sudden jump to a finished knot, camera movement, cuts"
        return ClipRequest(operations: ops.map(\.id), strategy: strategy, prompt: prompt, negativePrompt: negative,
                           referenceImages: materials.referenceImages, referenceVideo: referenceVideo, seconds: max(5, min(10, Double(ops.count))))
    }
}
