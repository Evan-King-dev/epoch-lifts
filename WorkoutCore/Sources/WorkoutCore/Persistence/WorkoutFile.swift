/// The top-level structure of the saved workouts file.
struct WorkoutFile: Codable {
    /// Increase when what this file saves has changed since the last build released to
    /// TestFlight, once per release (ADR-008).
    static let currentFormatVersion = 2

    var formatVersion: Int
    var workouts: [Workout]
}
