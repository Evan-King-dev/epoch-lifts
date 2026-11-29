/// Keeps custom exercises in memory only. Used for tests and SwiftUI previews.
public final class InMemoryExerciseStorage: ExerciseStorage {
    private var customExercises: [CustomExercise]

    public init(customExercises: [CustomExercise] = []) {
        self.customExercises = customExercises
    }

    public func loadCustomExercises() -> [CustomExercise] {
        customExercises
    }

    public func saveCustomExercises(_ customExercises: [CustomExercise]) {
        self.customExercises = customExercises
    }
}
