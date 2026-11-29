import Foundation

/// Keeps the custom exercises in a single JSON file, for example
/// `Application Support/exercises.json` (ADR-008, ADR-019).
public struct FileExerciseStorage: ExerciseStorage {
    /// Location of the JSON file. The app uses its Application Support folder; tests use a
    /// temporary folder. Changing the folder or the file name would hide existing custom exercises.
    /// The folder is created on the first save, since iOS doesn't create Application Support.
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadCustomExercises() throws -> [CustomExercise] {
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else {
            return []
        }

        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()

        let header = try decoder.decode(ExerciseFileHeader.self, from: data)
        guard header.formatVersion <= ExerciseFile.currentFormatVersion else {
            throw ExerciseStorageError.unsupportedFormatVersion(header.formatVersion)
        }

        return try decoder.decode(ExerciseFile.self, from: data).customExercises
    }

    /// Writes to a temporary file and then replaces the old one, so a failed save
    /// never leaves a partially written file.
    public func saveCustomExercises(_ customExercises: [CustomExercise]) throws {
        let file = ExerciseFile(formatVersion: ExerciseFile.currentFormatVersion, customExercises: customExercises)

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
