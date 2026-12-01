import Foundation
import Testing
import WorkoutCore

private let hackSquat = ExerciseType(id: "custom-6f1c1c1e-0a53-4c58-9d8b-0d7a3f6f2b10", name: "Hack Squat")
private let cableRow = ExerciseType(id: "custom-0b9d8f5a-7f0e-4a7c-8a59-1c2d3e4f5a6b", name: "Cable Row")

/// One active and one archived custom exercise, in creation order.
private let sampleExercises = [
    CustomExercise(exercise: hackSquat),
    CustomExercise(exercise: cableRow, isArchived: true),
]

/// A file URL inside a new, empty temporary folder. The folder is not created.
private func makeTemporaryFileURL() -> (folder: URL, file: URL) {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    return (folder, folder.appending(path: "exercises.json"))
}

struct InMemoryExerciseStorageTests {

    @Test func startsEmptyByDefault() {
        #expect(InMemoryExerciseStorage().loadCustomExercises().isEmpty)
    }

    @Test func saveThenLoadReturnsSameExercises() {
        let storage = InMemoryExerciseStorage()
        storage.saveCustomExercises(sampleExercises)
        #expect(storage.loadCustomExercises() == sampleExercises)
    }
}

struct FileExerciseStorageTests {

    @Test func missingFileLoadsEmpty() throws {
        let (_, file) = makeTemporaryFileURL()
        #expect(try FileExerciseStorage(fileURL: file).loadCustomExercises().isEmpty)
    }

    @Test func saveThenLoadReturnsSameExercisesInOrder() throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }

        try FileExerciseStorage(fileURL: file).saveCustomExercises(sampleExercises)
        let loaded = try FileExerciseStorage(fileURL: file).loadCustomExercises()

        #expect(loaded == sampleExercises)
    }

    @Test func secondSaveReplacesFirst() throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }
        let storage = FileExerciseStorage(fileURL: file)

        try storage.saveCustomExercises(sampleExercises)
        try storage.saveCustomExercises([])

        #expect(try storage.loadCustomExercises().isEmpty)
    }

    @Test func savedFileHasExpectedStructure() throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }

        try FileExerciseStorage(fileURL: file).saveCustomExercises(sampleExercises)

        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
        let json = try #require(object as? [String: Any])
        #expect(Set(json.keys) == ["formatVersion", "customExercises"])
        #expect(json["formatVersion"] as? Int == 1)

        let entries = try #require(json["customExercises"] as? [[String: Any]])
        let first = try #require(entries.first)
        #expect(Set(first.keys) == ["exercise", "isArchived"])
        #expect(first["isArchived"] as? Bool == false)
        #expect(first["exercise"] as? [String: String] == ["id": hackSquat.id, "name": hackSquat.name])
    }

    /// A literal version 1 file. Every later version of the app must still decode it.
    @Test func version1FileStillDecodes() throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let json = """
            {
              "formatVersion": 1,
              "customExercises": [
                {
                  "exercise": { "id": "custom-6f1c1c1e-0a53-4c58-9d8b-0d7a3f6f2b10", "name": "Hack Squat" },
                  "isArchived": false
                },
                {
                  "exercise": { "id": "custom-0b9d8f5a-7f0e-4a7c-8a59-1c2d3e4f5a6b", "name": "Cable Row" },
                  "isArchived": true
                }
              ]
            }
            """
        try Data(json.utf8).write(to: file)

        #expect(try FileExerciseStorage(fileURL: file).loadCustomExercises() == sampleExercises)
    }

    /// The last three are partial: an entry with no `exercise`, an entry with no `isArchived`, and
    /// an exercise with no `name`.
    @Test(arguments: [
        "not json",
        "",
        #"{"formatVersion": 1}"#,
        #"{"customExercises": []}"#,
        #"{"formatVersion": 1, "customExercises": [{"isArchived": false}]}"#,
        """
        {"formatVersion": 1, "customExercises": [
        {"exercise": {"id": "custom-6f1c1c1e-0a53-4c58-9d8b-0d7a3f6f2b10", "name": "Hack Squat"}}]}
        """,
        """
        {"formatVersion": 1, "customExercises": [
        {"exercise": {"id": "custom-6f1c1c1e-0a53-4c58-9d8b-0d7a3f6f2b10"}, "isArchived": false}]}
        """,
    ])
    func corruptFileThrowsAndIsLeftUnchanged(contents: String) throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let corrupt = Data(contents.utf8)
        try corrupt.write(to: file)

        #expect(throws: (any Error).self) {
            try FileExerciseStorage(fileURL: file).loadCustomExercises()
        }
        #expect(try Data(contentsOf: file) == corrupt)
    }

    /// The contents don't match version 1, so this also checks the version is read first.
    @Test func newerFormatVersionThrowsAndIsLeftUnchanged() throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let newer = Data(#"{"formatVersion": 2, "customExercises": {}}"#.utf8)
        try newer.write(to: file)

        #expect(throws: ExerciseStorageError.unsupportedFormatVersion(2)) {
            try FileExerciseStorage(fileURL: file).loadCustomExercises()
        }
        #expect(try Data(contentsOf: file) == newer)
    }

    /// A read-only folder blocks the temporary file an atomic save needs, while the old file
    /// itself stays writable: only a save that overwrites in place would change it.
    @Test func failedSaveLeavesOldFileUnchanged() throws {
        let (folder, file) = makeTemporaryFileURL()
        let folderPath = folder.path(percentEncoded: false)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folderPath)
            try? FileManager.default.removeItem(at: folder)
        }
        let storage = FileExerciseStorage(fileURL: file)
        try storage.saveCustomExercises(sampleExercises)
        let saved = try Data(contentsOf: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folderPath)

        #expect(throws: (any Error).self) {
            try storage.saveCustomExercises([])
        }
        #expect(try Data(contentsOf: file) == saved)
    }
}
