import Foundation

/// An exercise the user created, and whether it is hidden from the picker (ADR-019).
public struct CustomExercise: Codable, Hashable, Identifiable, Sendable {
    /// The catalogue entry. Its ID never changes; a rename changes only its name.
    public var exercise: ExerciseType

    /// True when hidden from the picker. Workouts that already use the exercise are unaffected.
    public var isArchived: Bool

    public var id: String { exercise.id }

    public init(exercise: ExerciseType, isArchived: Bool = false) {
        self.exercise = exercise
        self.isArchived = isArchived
    }
}

extension ExerciseType {
    /// Makes an exercise with a new ID: `"custom-"` and a lowercased UUID. The prefix is
    /// only a label, so code must never parse it: an exercise is custom if it is in the
    /// custom list (ADR-019).
    ///
    /// Doesn't check the name; `ExerciseCatalogue.create(name:)` does.
    public static func makeCustom(name: String) -> ExerciseType {
        ExerciseType(id: "custom-" + UUID().uuidString.lowercased(), name: name)
    }
}
