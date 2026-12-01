/// The top-level structure of the saved templates file.
struct TemplateFile: Codable {
    /// Increase when what this file saves has changed since the last build released to
    /// TestFlight, once per release (ADR-008).
    static let currentFormatVersion = 1

    var formatVersion: Int
    var templates: [WorkoutTemplate]
}

/// Decodes only `formatVersion`, so the version can be checked before decoding the rest.
struct TemplateFileHeader: Decodable {
    var formatVersion: Int
}
