/// The top-level structure of the saved custom exercises file.
struct ExerciseFile: Codable {
    /// Increase when what this file saves has changed since the last build released to
    /// TestFlight, once per release (ADR-008).
    static let currentFormatVersion = 1

    var formatVersion: Int
    var customExercises: [CustomExercise]
}
