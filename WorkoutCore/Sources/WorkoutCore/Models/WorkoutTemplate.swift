import Foundation

/// A named list of exercises to start a workout from (ADR-020).
///
/// The name and exercise rules are checked by `TemplateList`, not here.
public struct WorkoutTemplate: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID

    public var name: String

    /// Exercises in the order they will be done. The same exercise may appear more than once.
    public var exercises: [TemplateExercise]

    /// Always makes a new ID, so an ID from a workout can't be reused.
    public init(name: String, exercises: [TemplateExercise]) {
        id = UUID()
        self.name = name
        self.exercises = exercises
    }
}
