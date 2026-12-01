/// The top-level structure of the saved workouts file.
struct WorkoutFile: Codable {
    /// Increase when what this file saves has changed since the last build released to
    /// TestFlight, once per release (ADR-008).
    static let currentFormatVersion = 2

    var formatVersion: Int
    var workouts: [Workout]
}

/// Decodes only `formatVersion`, so the version can be checked before decoding the rest.
struct WorkoutFileHeader: Decodable {
    var formatVersion: Int
}
