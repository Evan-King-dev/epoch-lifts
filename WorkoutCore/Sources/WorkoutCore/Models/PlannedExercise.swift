import Foundation

/// An exercise to start a workout with, and its planned rest (ADR-020).
///
/// Separate from `TemplateExercise`: it has no ID, so template IDs can't reach a workout, and
/// it isn't `Codable`, because it's never saved.
public struct PlannedExercise: Equatable, Sendable {
    /// The exercise with its current name, already looked up, or the template's own copy if
    /// the catalogue doesn't have it.
    public let exercise: ExerciseType

    /// Planned rest after each set, in seconds. `nil` means the global duration. Never clamped here.
    public let restDuration: TimeInterval?

    /// `restDuration` has no default, so it can't be left out by mistake.
    public init(exercise: ExerciseType, restDuration: TimeInterval?) {
        self.exercise = exercise
        self.restDuration = restDuration
    }
}
