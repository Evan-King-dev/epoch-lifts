/// The top-level structure of the saved templates file.
struct TemplateFile: Codable {
    /// Increase when the saved format changes in a way old code cannot read, and add a migration.
    static let currentFormatVersion = 1

    var formatVersion: Int
    var templates: [WorkoutTemplate]
}

/// Decodes only `formatVersion`, so the version can be checked before decoding the rest.
struct TemplateFileHeader: Decodable {
    var formatVersion: Int
}
