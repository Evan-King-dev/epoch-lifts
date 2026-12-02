import Foundation

/// The weight and reps typed into a set's form, for logging a new set or editing a saved one,
/// with the shared validation for both (ADR-011).
///
/// A value type, so the set being logged and an open edit each hold their own copy and never
/// change each other.
public struct SetDraft: Equatable, Sendable {
    /// Text in the weight box, in pounds.
    public var weightText: String

    /// Text in the reps box.
    public var repsText: String

    /// Shown when a box held an invalid value at the last `validated()`. Typing doesn't clear
    /// it; the next successful `validated()` does.
    public private(set) var errorMessage: String?

    private static let invalidWeightMessage = "Enter a weight of 0 or more (0 means bodyweight)."
    private static let invalidRepsMessage = "Enter reps as a whole number, 1 or more."

    /// - Parameters:
    ///   - weightText: The weight box's starting text, empty or pre-filled.
    ///   - repsText: The reps box's starting text, empty or pre-filled.
    public init(weightText: String = "", repsText: String = "") {
        self.weightText = weightText
        self.repsText = repsText
    }

    /// Parses both boxes with `SetInput`, checking the weight first.
    /// - Returns: The weight and reps, or `nil` with `errorMessage` set if either box is invalid.
    public mutating func validated() -> (weightLb: Double, reps: Int)? {
        guard let weightLb = SetInput.weightLb(from: weightText) else {
            errorMessage = Self.invalidWeightMessage
            return nil
        }
        guard let reps = SetInput.reps(from: repsText) else {
            errorMessage = Self.invalidRepsMessage
            return nil
        }
        errorMessage = nil
        return (weightLb, reps)
    }
}
