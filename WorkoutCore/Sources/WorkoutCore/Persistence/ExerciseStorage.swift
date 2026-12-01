/// Somewhere the custom exercises are kept between app launches (ADR-019). Built-in
/// exercises are defined in code and never saved.
///
/// Implementations: `FileExerciseStorage` for the app,
/// `InMemoryExerciseStorage` for tests and previews.
/// This is the repository pattern, as in `WorkoutStorage`.
public protocol ExerciseStorage {
    /// Returns every custom exercise, archived ones included, in creation order. Returns an
    /// empty list when nothing has been saved yet.
    /// Throws if saved data exists but cannot be read. Callers must not save over it in that case.
    /// Data from a newer version of the app throws `ExerciseStorageError.unsupportedFormatVersion`.
    func loadCustomExercises() throws -> [CustomExercise]

    /// Replaces the saved custom exercises with `customExercises`.
    func saveCustomExercises(_ customExercises: [CustomExercise]) throws
}

/// Errors specific to reading saved custom exercises.
public enum ExerciseStorageError: Error, Equatable {
    /// The file was written by a newer version of the app.
    case unsupportedFormatVersion(Int)
}
