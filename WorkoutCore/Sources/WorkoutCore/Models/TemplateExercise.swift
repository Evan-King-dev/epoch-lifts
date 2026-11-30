import Foundation

/// One exercise within a workout template (ADR-020).
public struct TemplateExercise: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID

    /// A copy of the exercise. Its name may be older than the catalogue's:
    /// `ExerciseCatalogue.currentVersion(of:)` has the current one.
    public var exercise: ExerciseType

    /// Planned rest after each set, in seconds. `nil` means the global duration. Kept exactly
    /// as given: it is clamped when used.
    public var restDuration: TimeInterval?

    /// Always makes a new ID, so an ID from a workout can't be reused.
    public init(exercise: ExerciseType, restDuration: TimeInterval? = nil) {
        id = UUID()
        self.exercise = exercise
        self.restDuration = restDuration
    }
}
