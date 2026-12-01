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

    private var file: VersionedJSONFile<TemplateFile> {
        VersionedJSONFile(
            fileURL: fileURL,
            currentFormatVersion: TemplateFile.currentFormatVersion,
            newerVersionError: { TemplateStorageError.unsupportedFormatVersion($0) }
        )
    }

    public func loadTemplates() throws -> [WorkoutTemplate] {
        try file.load()?.templates ?? []
    }

    /// Writes to a temporary file and then replaces the old one, so a failed save
    /// never leaves a partially written file.
    public func saveTemplates(_ templates: [WorkoutTemplate]) throws {
        try file.save(TemplateFile(formatVersion: TemplateFile.currentFormatVersion, templates: templates))
    }
}
