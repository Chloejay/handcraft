import Foundation

// Craft knowledge as data. A technique is described with a few generic moves (a cord moves
// from one position to another, passing over or under each cord it crosses, optionally through
// a loop), so new techniques are added by writing knowledge, not code. Every entry is checked
// when loaded; an entry that does not check is rejected, not repaired.

public enum PartKind: String, Codable, Sendable {
    case hardware, attachment, cover, body, finish
}

public enum Pass: String, Codable, Sendable { case over, under }

public enum Edge: String, Codable, Sendable { case left, right }

/// A position in the left-to-right order of cords, seen from the front with the anchor at the top.
public enum Position: Codable, Equatable, Sendable {
    case edge(Edge)
    case index(Int)

    private enum CodingKeys: String, CodingKey { case edge, index }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let edge = try c.decodeIfPresent(Edge.self, forKey: .edge) { self = .edge(edge) }
        else { self = .index(try c.decode(Int.self, forKey: .index)) }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .edge(let edge): try c.encode(edge, forKey: .edge)
        case .index(let index): try c.encode(index, forKey: .index)
        }
    }

    func resolve(count: Int) -> Int {
        switch self {
        case .edge(.left): 0
        case .edge(.right): count - 1
        case .index(let i): i
        }
    }
}

public struct Cord: Codable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let role: String
}

/// One generic move. `passes` lists over/under for each cord crossed, in the order the moving cord meets them.
public struct MoveRule: Codable, Equatable, Sendable {
    public let move: Position
    public let role: String
    public let to: Position
    public let passes: [Pass]
    public let leavesLoop: Bool?
    public let throughLoopOfPrevious: Bool?
    public let thenTighten: Bool?
}

public struct Signature: Codable, Equatable, Sendable {
    public let expects: [String]
    public let excludes: [String]
}

public struct RepeatRange: Codable, Equatable, Sendable {
    public let min: Int
    public let max: Int
}

public struct Variant: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let signature: Signature
    /// Body techniques: the motifs of one repeat unit, and how many units are supported.
    public let unitName: String?
    public let unit: [String]?
    public let repeats: RepeatRange?
    /// Manual parts: written steps. Absent when Morrow can recognise the part but has no method for it.
    public let procedure: [String]?
}

public struct Material: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable { case heuristicUnverified, measured }
    public let status: Status
    public let note: String
}

public struct KnowledgeEntry: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let id: String
    public let version: Int
    public let kind: PartKind
    public let name: String
    public let aliases: [String]
    public let summary: String
    public let provenance: String
    /// "notPerformed" until a real build is photographed and reviewed.
    public let physicalValidation: String
    public let cords: [Cord]?
    public let fixedRoles: [String]?
    public let motifs: [String: [MoveRule]]?
    public let variants: [Variant]
    public let colourNote: String?
    /// For n colours, element n-1 maps each cord to a colour index below n.
    public let colourLayouts: [[String: Int]]?
    public let material: Material?
    public let parts: [String]?
    /// Entries in the same region that must be done before this one.
    public let after: [String]?
    public let safety: [String]
    /// How each cord role is named when spoken, such as "working end".
    public let roleNames: [String: String]?
    /// Text in other languages, keyed by language such as "zh-Hans". Structure is never localised.
    public let localized: [String: Localization]?

    public func variant(_ id: String) -> Variant? { variants.first { $0.id == id } }

    /// The entry's words in `language`, falling back to English for anything not translated.
    public func text(_ language: String) -> EntryText {
        let l = localized?[language]
        return EntryText(
            name: l?.name ?? name,
            variantName: { id in l?.variants?[id]?.name ?? self.variant(id)?.name ?? id },
            unitName: { id in l?.variants?[id]?.unitName ?? self.variant(id)?.unitName ?? "repeat" },
            procedure: { id in l?.variants?[id]?.procedure ?? self.variant(id)?.procedure },
            parts: l?.parts ?? parts ?? [],
            safety: l?.safety ?? safety,
            roleName: { role in l?.roleNames?[role] ?? self.roleNames?[role] ?? role })
    }
}

public struct Localization: Codable, Equatable, Sendable {
    public struct VariantText: Codable, Equatable, Sendable {
        public let name: String?
        public let unitName: String?
        public let procedure: [String]?
    }
    public let name: String?
    public let variants: [String: VariantText]?
    public let parts: [String]?
    public let safety: [String]?
    public let roleNames: [String: String]?
}

public struct EntryText {
    public let name: String
    public let variantName: (String) -> String
    public let unitName: (String) -> String
    public let procedure: (String) -> [String]?
    public let parts: [String]
    public let safety: [String]
    public let roleName: (String) -> String
}

public struct Feature: Codable, Equatable, Sendable {
    public let id: String
    public let meaning: String
}

public enum KnowledgeError: Error, Equatable, Sendable {
    case unsupportedSchemaVersion(String)
    case duplicateEntry(String)
    case unknownFeature(entry: String, feature: String)
    case bodyWithoutCords(String)
    case duplicateCord(entry: String, cord: String)
    case invalidColourLayout(entry: String, colours: Int)
    case invalidLocalization(entry: String, language: String)
    case unknownMotif(entry: String, motif: String)
    case bodyVariantWithoutUnit(entry: String, variant: String)
    case invalidRepeatRange(entry: String, variant: String)
    case manualPartWithUnit(entry: String, variant: String)
    case variantFailsToCompile(entry: String, variant: String, error: String)
}

/// The knowledge the agent reasons over: a feature vocabulary and checked entries.
public struct KnowledgeBase: Sendable {
    public static let schemaVersion = 1

    public let features: [Feature]
    public let entries: [KnowledgeEntry]

    public func entry(_ id: String) -> KnowledgeEntry? { entries.first { $0.id == id } }
    public var featureIDs: Set<String> { Set(features.map(\.id)) }

    /// Checks every entry: known features only, consistent cords and motifs, and every body
    /// variant compiles to a valid sequence at its minimum and maximum length.
    public init(features: [Feature], entries: [KnowledgeEntry]) throws {
        let vocabulary = Set(features.map(\.id))
        var seen = Set<String>()
        for entry in entries {
            guard entry.schemaVersion == Self.schemaVersion else { throw KnowledgeError.unsupportedSchemaVersion(entry.id) }
            guard seen.insert(entry.id).inserted else { throw KnowledgeError.duplicateEntry(entry.id) }
            for variant in entry.variants {
                for feature in variant.signature.expects + variant.signature.excludes where !vocabulary.contains(feature) {
                    throw KnowledgeError.unknownFeature(entry: entry.id, feature: feature)
                }
            }
            // A translation must say the same thing step for step, so spoken and written guides agree.
            for (language, l) in entry.localized ?? [:] {
                for (id, text) in l.variants ?? [:] {
                    guard let variant = entry.variant(id), (text.procedure?.count ?? variant.procedure?.count) == variant.procedure?.count else {
                        throw KnowledgeError.invalidLocalization(entry: entry.id, language: language)
                    }
                }
                if let parts = l.parts, parts.count != (entry.parts ?? []).count { throw KnowledgeError.invalidLocalization(entry: entry.id, language: language) }
                if let safety = l.safety, safety.count != entry.safety.count { throw KnowledgeError.invalidLocalization(entry: entry.id, language: language) }
            }
            if entry.kind == .body {
                guard let cords = entry.cords, !cords.isEmpty else { throw KnowledgeError.bodyWithoutCords(entry.id) }
                var ids = Set<String>()
                for cord in cords where !ids.insert(cord.id).inserted { throw KnowledgeError.duplicateCord(entry: entry.id, cord: cord.id) }
                for (n, layout) in (entry.colourLayouts ?? []).enumerated() {
                    guard Set(layout.keys) == ids, layout.values.allSatisfy({ (0...n).contains($0) }) else {
                        throw KnowledgeError.invalidColourLayout(entry: entry.id, colours: n + 1)
                    }
                }
                for variant in entry.variants {
                    guard let unit = variant.unit, !unit.isEmpty, let repeats = variant.repeats else {
                        throw KnowledgeError.bodyVariantWithoutUnit(entry: entry.id, variant: variant.id)
                    }
                    guard repeats.min >= 1, repeats.min <= repeats.max else {
                        throw KnowledgeError.invalidRepeatRange(entry: entry.id, variant: variant.id)
                    }
                    for motif in unit where entry.motifs?[motif] == nil { throw KnowledgeError.unknownMotif(entry: entry.id, motif: motif) }
                    for count in [repeats.min, repeats.max] {
                        do { _ = try WeaveCompiler.compile(entry, variant: variant.id, repeats: count) }
                        catch { throw KnowledgeError.variantFailsToCompile(entry: entry.id, variant: variant.id, error: "\(error)") }
                    }
                }
            } else {
                for variant in entry.variants where variant.unit != nil {
                    throw KnowledgeError.manualPartWithUnit(entry: entry.id, variant: variant.id)
                }
            }
        }
        self.features = features
        self.entries = entries
    }

    /// The knowledge shipped with Morrow, from the `Knowledge` folder of this module.
    public static func bundled() throws -> KnowledgeBase {
        let decoder = JSONDecoder()
        let urls = Bundle.module.urls(forResourcesWithExtension: "json", subdirectory: "Knowledge") ?? []
        var features: [Feature] = []
        var entries: [KnowledgeEntry] = []
        for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let data = try Data(contentsOf: url)
            if url.lastPathComponent == "features.json" {
                struct Vocabulary: Decodable { let schemaVersion: Int; let features: [Feature] }
                let vocabulary = try decoder.decode(Vocabulary.self, from: data)
                guard vocabulary.schemaVersion == schemaVersion else { throw KnowledgeError.unsupportedSchemaVersion("features") }
                features = vocabulary.features
            } else {
                entries.append(try decoder.decode(KnowledgeEntry.self, from: data))
            }
        }
        return try KnowledgeBase(features: features, entries: entries)
    }
}
