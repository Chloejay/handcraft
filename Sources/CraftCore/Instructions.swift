import Foundation

// Lesson text derived only from the IR, so in every language the words and the diagram describe the
// same strands, side and order. Each phrase is a fixed, reviewed sentence per language; nothing is
// translated at run time.

/// Languages the lesson text is written in.
public enum LessonLanguage: String, CaseIterable, Sendable {
    case english = "en", german = "de", simplifiedChinese = "zh-Hans"

    /// The first supported language among preferred identifiers such as "de-CH" or "zh-Hans-CN", else English.
    /// Traditional Chinese is not supported, so "zh-TW" or "zh-Hant" falls through to the next preference.
    public init(preferred identifiers: [String]) {
        for identifier in identifiers {
            let language = Locale.Language(identifier: Locale.Language(identifier: identifier).maximalIdentifier)
            switch language.languageCode?.identifier {
            case "en": self = .english; return
            case "de": self = .german; return
            case "zh" where language.script?.identifier == "Hans": self = .simplifiedChinese; return
            default: continue
            }
        }
        self = .english
    }
}

extension Lane {
    public func name(in language: LessonLanguage) -> String {
        switch (language, self) {
        case (.english, .left): "left"
        case (.english, .centre): "centre"
        case (.english, .right): "right"
        case (.german, .left): "links"
        case (.german, .centre): "Mitte"
        case (.german, .right): "rechts"
        case (.simplifiedChinese, .left): "左"
        case (.simplifiedChinese, .centre): "中"
        case (.simplifiedChinese, .right): "右"
        }
    }
}

extension CrossingOperation {
    /// Validated operations only cross from an outer lane, so the centre never appears as `from`.
    public func instruction(in language: LessonLanguage) -> String {
        let over = over.label, under = under.label
        switch (language, from == .left) {
        case (.english, true): return "Bring strand \(over) from the left over strand \(under) into the centre."
        case (.english, false): return "Bring strand \(over) from the right over strand \(under) into the centre."
        case (.german, true): return "Lege Strang \(over) von links über Strang \(under) in die Mitte."
        case (.german, false): return "Lege Strang \(over) von rechts über Strang \(under) in die Mitte."
        // Chinese cord-craft notation names cords "A 线", "B 线" and says one cord 压 (presses over) another.
        case (.simplifiedChinese, true): return "把左侧的 \(over) 线压过 \(under) 线，放到中间。"
        case (.simplifiedChinese, false): return "把右侧的 \(over) 线压过 \(under) 线，放到中间。"
        }
    }
}

extension Arrangement {
    /// For example "Left B, centre A, right C", "Links B, Mitte A, rechts C" or "左 B，中 A，右 C".
    public func spokenDescription(in language: LessonLanguage) -> String {
        let l = self[.left].label, c = self[.centre].label, r = self[.right].label
        switch language {
        case .english: return "Left \(l), centre \(c), right \(r)"
        case .german: return "Links \(l), Mitte \(c), rechts \(r)"
        case .simplifiedChinese: return "左 \(l)，中 \(c)，右 \(r)"
        }
    }
}

extension CraftRecipe {
    public func title(in language: LessonLanguage) -> String {
        guard technique == .flatBraid3 else { return title }
        switch language {
        case .english: return "Three-strand flat braid"
        case .german: return "Flacher Dreierzopf"
        case .simplifiedChinese: return "三股辫"
        }
    }

    public func instruction(at index: Int, in language: LessonLanguage) -> String? {
        operations.indices.contains(index) ? operations[index].instruction(in: language) : nil
    }
}
