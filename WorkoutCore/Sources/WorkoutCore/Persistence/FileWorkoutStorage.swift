import Foundation

/// Keeps the workout history in a single JSON file, for example
/// `Application Support/workouts.json` (ADR-008).
public struct FileWorkoutStorage: WorkoutStorage {
    /// Location of the JSON file. The app uses its Application Support folder; tests use a
    /// temporary folder. Changing the folder or the file name would hide existing history.
    /// The folder is created on the first save, since iOS doesn't create Application Support.
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    private var file: VersionedJSONFile<WorkoutFile> {
        VersionedJSONFile(
            fileURL: fileURL,
            currentFormatVersion: WorkoutFile.currentFormatVersion,
            newerVersionError: { WorkoutStorageError.unsupportedFormatVersion($0) }
        )
    }

    public func loadWorkouts() throws -> [Workout] {
        try file.load()?.workouts ?? []
    }

    /// Writes to a temporary file and then replaces the old one, so a failed save
    /// never leaves a partially written file.
    public func saveWorkouts(_ workouts: [Workout]) throws {
        try file.save(WorkoutFile(formatVersion: WorkoutFile.currentFormatVersion, workouts: workouts))
    }
}
