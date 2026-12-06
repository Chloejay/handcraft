import Foundation

// Text derived only from the IR, so the words and the diagram describe the same operation.

extension CrossingOperation {
    public var instruction: String {
        "Bring strand \(over.label) from the \(from.name) over strand \(under.label) into the centre."
    }
}

extension Arrangement {
    /// For example "Left B, centre A, right C".
    public var spokenDescription: String {
        "Left \(self[.left].label), centre \(self[.centre].label), right \(self[.right].label)"
    }
}

extension CraftRecipe {
    public func instruction(at index: Int) -> String? {
        operations.indices.contains(index) ? operations[index].instruction : nil
    }
}
