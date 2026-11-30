import Foundation

/// Keeps the workout templates in a single JSON file, for example
/// `Application Support/templates.json` (ADR-008, ADR-020).
public struct FileTemplateStorage: TemplateStorage {
    /// Location of the JSON file. The app uses its Application Support folder; tests use a
    /// temporary folder. Changing the folder or the file name would hide existing templates.
    /// The folder is created on the first save, since iOS doesn't create Application Support.
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadTemplates() throws -> [WorkoutTemplate] {
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else {
            return []
        }

        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()

        let header = try decoder.decode(TemplateFileHeader.self, from: data)
        guard header.formatVersion <= TemplateFile.currentFormatVersion else {
            throw TemplateStorageError.unsupportedFormatVersion(header.formatVersion)
        }

        return try decoder.decode(TemplateFile.self, from: data).templates
    }

    /// Writes to a temporary file and then replaces the old one, so a failed save
    /// never leaves a partially written file.
    public func saveTemplates(_ templates: [WorkoutTemplate]) throws {
        let file = TemplateFile(formatVersion: TemplateFile.currentFormatVersion, templates: templates)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(file)

        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: fileURL, options: .atomic)
    }
}
