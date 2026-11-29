/// The top-level structure of the saved custom exercises file.
struct ExerciseFile: Codable {
    /// Increase when the saved format changes in a way old code cannot read, and add a migration.
    static let currentFormatVersion = 1

    var formatVersion: Int
    var customExercises: [CustomExercise]
}

/// Decodes only `formatVersion`, so the version can be checked before decoding the rest.
struct ExerciseFileHeader: Decodable {
    var formatVersion: Int
}
