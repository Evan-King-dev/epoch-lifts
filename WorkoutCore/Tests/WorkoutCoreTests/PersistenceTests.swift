import Foundation
import Testing
import WorkoutCore

private let start = Date(timeIntervalSince1970: 1_800_000_000)
private let oneHourLater = start.addingTimeInterval(3600)

/// One finished workout with sets from two sources, and one active workout. The exercise has
/// a rest duration, so every key is saved.
private func sampleWorkouts() -> [Workout] {
    let bench = LoggedExercise(
        exercise: ExerciseType.defaults[0],
        sets: [
            LoggedSet(reps: 8, weightLb: 135, completedAt: start, repSource: .manual),
            LoggedSet(reps: 6, weightLb: 22.5, completedAt: oneHourLater, repSource: .watch),
        ],
        restDuration: 90
    )
    return [
        Workout(startedAt: start, endedAt: oneHourLater, exercises: [bench]),
        Workout(startedAt: oneHourLater),
    ]
}

/// A literal version 1 file.
private let version1JSON = """
    {
      "formatVersion": 1,
      "workouts": [
        {
          "id": "A1B2C3D4-0000-4000-8000-000000000001",
          "startedAt": 821692800,
          "endedAt": 821696400,
          "exercises": [
            {
              "id": "A1B2C3D4-0000-4000-8000-000000000002",
              "exercise": { "id": "bench-press", "name": "Bench Press" },
              "sets": [
                {
                  "id": "A1B2C3D4-0000-4000-8000-000000000003",
                  "reps": 8,
                  "weightLb": 22.5,
                  "completedAt": 821692860,
                  "repSource": "manual"
                }
              ]
            }
          ]
        },
        {
          "id": "A1B2C3D4-0000-4000-8000-000000000004",
          "startedAt": 821696400,
          "exercises": []
        }
      ]
    }
    """

/// A file URL inside a new, empty temporary folder. The folder is not created.
private func makeTemporaryFileURL() -> (folder: URL, file: URL) {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    return (folder, folder.appending(path: "workouts.json"))
}

struct InMemoryWorkoutStorageTests {

    @Test func startsEmptyByDefault() {
        #expect(InMemoryWorkoutStorage().loadWorkouts().isEmpty)
    }

    @Test func saveThenLoadReturnsSameWorkouts() {
        let workouts = sampleWorkouts()
        let storage = InMemoryWorkoutStorage()
        storage.saveWorkouts(workouts)
        #expect(storage.loadWorkouts() == workouts)
    }
}

struct FileWorkoutStorageTests {

    @Test func missingFileLoadsEmpty() throws {
        let (_, file) = makeTemporaryFileURL()
        let storage = FileWorkoutStorage(fileURL: file)
        #expect(try storage.loadWorkouts().isEmpty)
    }

    @Test func saveThenLoadReturnsSameWorkouts() throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }

        let workouts = sampleWorkouts()
        try FileWorkoutStorage(fileURL: file).saveWorkouts(workouts)
        let loaded = try FileWorkoutStorage(fileURL: file).loadWorkouts()

        #expect(loaded == workouts)
    }

    @Test func secondSaveReplacesFirst() throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }
        let storage = FileWorkoutStorage(fileURL: file)

        try storage.saveWorkouts(sampleWorkouts())
        try storage.saveWorkouts([])

        #expect(try storage.loadWorkouts().isEmpty)
    }

    /// Keys are permanent once released (ADR-007). The first workout has ended and its exercise
    /// has a rest duration because a nil value is left out of the file, which would hide a
    /// changed key.
    @Test func savedFileHasExactKeys() throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }
        let workouts = sampleWorkouts()

        try FileWorkoutStorage(fileURL: file).saveWorkouts(workouts)

        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
        let json = try #require(object as? [String: Any])
        #expect(Set(json.keys) == ["formatVersion", "workouts"])
        #expect(json["formatVersion"] as? Int == 2)

        let workout = try #require((json["workouts"] as? [[String: Any]])?.first)
        #expect(Set(workout.keys) == ["id", "startedAt", "endedAt", "exercises"])
        #expect(workout["id"] as? String == workouts[0].id.uuidString)
        #expect(workout["startedAt"] as? Double == start.timeIntervalSinceReferenceDate)
        #expect(workout["endedAt"] as? Double == oneHourLater.timeIntervalSinceReferenceDate)

        let loggedExercise = try #require((workout["exercises"] as? [[String: Any]])?.first)
        #expect(Set(loggedExercise.keys) == ["id", "exercise", "sets", "restDuration"])
        #expect(loggedExercise["id"] as? String == workouts[0].exercises[0].id.uuidString)
        #expect(loggedExercise["restDuration"] as? Double == 90)

        let exercise = try #require(loggedExercise["exercise"] as? [String: String])
        #expect(exercise == ["id": "bench-press", "name": "Bench Press"])

        let sets = try #require(loggedExercise["sets"] as? [[String: Any]])
        let set = try #require(sets.first)
        #expect(Set(set.keys) == ["id", "reps", "weightLb", "completedAt", "repSource"])
        #expect(set["id"] as? String == workouts[0].exercises[0].sets[0].id.uuidString)
        #expect(set["reps"] as? Int == 8)
        #expect(set["weightLb"] as? Double == 135)
        #expect(set["completedAt"] as? Double == start.timeIntervalSinceReferenceDate)
        #expect(sets.map { $0["repSource"] as? String } == ["manual", "watch"])
    }

    /// A literal version 1 file. Every later version of the app must still decode it. Dates
    /// are in seconds since 2001-01-01. The second workout has no `endedAt`, and version 1 has
    /// no `restDuration`.
    @Test func version1FileStillDecodes() throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(version1JSON.utf8).write(to: file)

        let workouts = try FileWorkoutStorage(fileURL: file).loadWorkouts()

        try #require(workouts.count == 2)
        let ended = workouts[0]
        #expect(ended.id.uuidString == "A1B2C3D4-0000-4000-8000-000000000001")
        #expect(ended.startedAt == start)
        #expect(ended.endedAt == oneHourLater)
        try #require(ended.exercises.count == 1)
        let loggedExercise = ended.exercises[0]
        #expect(loggedExercise.id.uuidString == "A1B2C3D4-0000-4000-8000-000000000002")
        #expect(loggedExercise.exercise == ExerciseType(id: "bench-press", name: "Bench Press"))
        #expect(loggedExercise.restDuration == nil)
        try #require(loggedExercise.sets.count == 1)
        let set = loggedExercise.sets[0]
        #expect(set.id.uuidString == "A1B2C3D4-0000-4000-8000-000000000003")
        #expect(set.reps == 8)
        #expect(set.weightLb == 22.5)
        #expect(set.completedAt == start.addingTimeInterval(60))
        #expect(set.repSource == .manual)

        let active = workouts[1]
        #expect(active.id.uuidString == "A1B2C3D4-0000-4000-8000-000000000004")
        #expect(active.startedAt == oneHourLater)
        #expect(active.endedAt == nil)
        #expect(active.exercises.isEmpty)
    }

    /// Version 1 needs no migration: only a save moves the file to version 2 (ADR-008).
    @Test func version1FileIsOnlyRewrittenByTheNextSave() throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let version1 = Data(version1JSON.utf8)
        try version1.write(to: file)
        let storage = FileWorkoutStorage(fileURL: file)

        let workouts = try storage.loadWorkouts()
        #expect(try Data(contentsOf: file) == version1)

        try storage.saveWorkouts(workouts)
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        #expect(json?["formatVersion"] as? Int == 2)
        #expect(try storage.loadWorkouts() == workouts)
    }

    /// Rest is clamped when used, never when saved or loaded.
    @Test(arguments: [nil, -5, 0, 60.5, 100_000])
    func restDurationSurvivesARoundTripUnchanged(seconds: TimeInterval?) throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }
        let bench = LoggedExercise(exercise: ExerciseType.defaults[0], restDuration: seconds)
        let storage = FileWorkoutStorage(fileURL: file)

        try storage.saveWorkouts([Workout(startedAt: start, exercises: [bench])])

        #expect(try storage.loadWorkouts().first?.exercises.first?.restDuration == seconds)
    }

    /// The last three are partial: a workout with no `exercises`, an exercise with no `sets`, and
    /// a set with no `reps`.
    @Test(arguments: [
        "not json",
        "",
        #"{"formatVersion": 1}"#,
        #"{"workouts": []}"#,
        #"{"formatVersion": 1, "workouts": [{"id": "A1B2C3D4-0000-4000-8000-000000000001", "startedAt": 821692800}]}"#,
        """
        {"formatVersion": 1, "workouts": [{"id": "A1B2C3D4-0000-4000-8000-000000000001", "startedAt": 821692800,
        "exercises": [{"id": "A1B2C3D4-0000-4000-8000-000000000002",
        "exercise": {"id": "bench-press", "name": "Bench Press"}}]}]}
        """,
        """
        {"formatVersion": 1, "workouts": [{"id": "A1B2C3D4-0000-4000-8000-000000000001", "startedAt": 821692800,
        "exercises": [{"id": "A1B2C3D4-0000-4000-8000-000000000002",
        "exercise": {"id": "bench-press", "name": "Bench Press"},
        "sets": [{"id": "A1B2C3D4-0000-4000-8000-000000000003", "weightLb": 135, "completedAt": 821692860,
        "repSource": "manual"}]}]}]}
        """,
    ])
    func corruptFileThrowsAndIsLeftUnchanged(contents: String) throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let corrupt = Data(contents.utf8)
        try corrupt.write(to: file)

        #expect(throws: (any Error).self) {
            try FileWorkoutStorage(fileURL: file).loadWorkouts()
        }
        #expect(try Data(contentsOf: file) == corrupt)
    }

    /// The contents don't match version 2, so this also checks the version is read first.
    @Test func newerFormatVersionThrowsAndIsLeftUnchanged() throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let newer = Data(#"{"formatVersion": 3, "workouts": {}}"#.utf8)
        try newer.write(to: file)

        #expect(throws: WorkoutStorageError.unsupportedFormatVersion(3)) {
            try FileWorkoutStorage(fileURL: file).loadWorkouts()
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
        let storage = FileWorkoutStorage(fileURL: file)
        try storage.saveWorkouts(sampleWorkouts())
        let saved = try Data(contentsOf: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folderPath)

        #expect(throws: (any Error).self) {
            try storage.saveWorkouts([])
        }
        #expect(try Data(contentsOf: file) == saved)
    }
}
