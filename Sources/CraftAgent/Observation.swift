import Foundation

/// Where a part of the piece is, from the anchor down.
public enum Region: String, Codable, CaseIterable, Sendable {
    case start, body, end

    var kinds: Set<String> {
        switch self {
        case .start: ["hardware", "attachment", "cover"]
        case .body: ["body"]
        case .end: ["finish"]
        }
    }
}

public struct ObservedFeature: Codable, Equatable, Sendable {
    public let feature: String
    public let region: Region
    /// How sure perception is that the feature is present, 0 to 1.
    public let confidence: Double

    public init(feature: String, region: Region, confidence: Double) {
        self.feature = feature
        self.region = region
        self.confidence = confidence
    }
}

public struct Estimate: Codable, Equatable, Sendable {
    public let value: Int
    public let confidence: Double
    public init(value: Int, confidence: Double) {
        self.value = value
        self.confidence = confidence
    }
}

/// What perception reports about an image. Today a person writes it; later a vision model may,
/// but it can only use feature IDs from the knowledge vocabulary, so the agent never reasons over
/// free-form guesses.
public struct Observation: Codable, Equatable, Sendable {
    public enum Source: String, Codable, Sendable { case handAnnotated, userConfirmed, visionModel }

    public let source: Source
    /// False unless someone has confirmed the image shows a real, physically made piece.
    public let provenanceVerified: Bool
    public let features: [ObservedFeature]
    public let colours: [String]
    /// Visible repeat units along one side of the body, such as bumps.
    public let repeatUnits: Estimate?
    public let notes: String?

    public init(source: Source, provenanceVerified: Bool, features: [ObservedFeature], colours: [String], repeatUnits: Estimate?, notes: String?) {
        self.source = source
        self.provenanceVerified = provenanceVerified
        self.features = features
        self.colours = colours
        self.repeatUnits = repeatUnits
        self.notes = notes
    }

    /// The same observation with colours measured from the photo.
    public func with(colours: [String]) -> Observation {
        Observation(source: source, provenanceVerified: provenanceVerified, features: features, colours: colours, repeatUnits: repeatUnits, notes: notes)
    }
}
