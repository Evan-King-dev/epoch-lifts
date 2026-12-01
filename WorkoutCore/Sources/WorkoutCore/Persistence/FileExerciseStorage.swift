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

    private var file: VersionedJSONFile<ExerciseFile> {
        VersionedJSONFile(
            fileURL: fileURL,
            currentFormatVersion: ExerciseFile.currentFormatVersion,
            newerVersionError: { ExerciseStorageError.unsupportedFormatVersion($0) }
        )
    }

    public func loadCustomExercises() throws -> [CustomExercise] {
        try file.load()?.customExercises ?? []
    }

    /// Writes to a temporary file and then replaces the old one, so a failed save
    /// never leaves a partially written file.
    public func saveCustomExercises(_ customExercises: [CustomExercise]) throws {
        try file.save(ExerciseFile(formatVersion: ExerciseFile.currentFormatVersion, customExercises: customExercises))
    }
}
