import Foundation

/// One exercise within a workout, with its sets in order.
public struct LoggedExercise: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID

    /// A copy of the exercise, so history keeps its name even if the catalogue changes (ADR-007).
    public var exercise: ExerciseType

    /// Sets in the order they were completed.
    public var sets: [LoggedSet]

    /// Planned rest after each set, in seconds: not the rest taken. `nil` means the global
    /// duration. Kept exactly as given: it is clamped when used (ADR-007).
    public var restDuration: TimeInterval?

    public init(
        id: UUID = UUID(),
        exercise: ExerciseType,
        sets: [LoggedSet] = [],
        restDuration: TimeInterval? = nil
    ) {
        self.id = id
        self.exercise = exercise
        self.sets = sets
        self.restDuration = restDuration
    }

    /// How long to rest after a set, in seconds: `restDuration` limited to the durations the
    /// user can pick, otherwise `globalDuration`. Never changes `restDuration` (ADR-018).
    public func effectiveRestDuration(globalDuration: TimeInterval) -> TimeInterval {
        guard let restDuration else { return globalDuration }
        return RestTimer.clampedDuration(restDuration)
    }
}
