import Foundation
import Testing
import WorkoutCore

private let bench = ExerciseType(id: "bench-press", name: "Bench Press")
private let hackSquat = ExerciseType(id: "custom-6f1c1c1e-0a53-4c58-9d8b-0d7a3f6f2b10", name: "Hack Squat")

/// Two templates in the user's order. The first entry has a rest duration, so every key is saved.
private let sampleTemplates = [
    WorkoutTemplate(
        name: "Push Day",
        exercises: [
            TemplateExercise(exercise: bench, restDuration: 90),
            TemplateExercise(exercise: hackSquat),
            TemplateExercise(exercise: bench),
        ]
    ),
    WorkoutTemplate(name: "Arm Day", exercises: [TemplateExercise(exercise: hackSquat, restDuration: 60.5)]),
]

/// A file URL inside a new, empty temporary folder. The folder is not created.
private func makeTemporaryFileURL() -> (folder: URL, file: URL) {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    return (folder, folder.appending(path: "templates.json"))
}

struct InMemoryTemplateStorageTests {

    @Test func startsEmptyByDefault() {
        #expect(InMemoryTemplateStorage().loadTemplates().isEmpty)
    }

    @Test func saveThenLoadReturnsSameTemplates() {
        let storage = InMemoryTemplateStorage()
        storage.saveTemplates(sampleTemplates)
        #expect(storage.loadTemplates() == sampleTemplates)
    }
}

struct FileTemplateStorageTests {

    @Test func missingFileLoadsEmpty() throws {
        let (_, file) = makeTemporaryFileURL()
        #expect(try FileTemplateStorage(fileURL: file).loadTemplates().isEmpty)
    }

    /// Also checks the folder is created on the first save, since it doesn't exist yet.
    @Test func saveThenLoadReturnsSameTemplatesInOrder() throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }

        try FileTemplateStorage(fileURL: file).saveTemplates(sampleTemplates)
        let loaded = try FileTemplateStorage(fileURL: file).loadTemplates()

        #expect(loaded == sampleTemplates)
    }

    /// Loading never applies the create rules, so odd values survive a round trip.
    @Test func emptyTemplateSurvivesARoundTrip() throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }
        let templates = [WorkoutTemplate(name: "", exercises: [])]

        try FileTemplateStorage(fileURL: file).saveTemplates(templates)

        #expect(try FileTemplateStorage(fileURL: file).loadTemplates() == templates)
    }

    @Test func secondSaveReplacesFirst() throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }
        let storage = FileTemplateStorage(fileURL: file)

        try storage.saveTemplates(sampleTemplates)
        try storage.saveTemplates([])

        #expect(try storage.loadTemplates().isEmpty)
    }

    /// Keys are permanent once released (ADR-020). The first entry has a rest duration because
    /// a nil one is left out of the file, which would hide a changed key.
    @Test func savedFileHasExactKeys() throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }

        try FileTemplateStorage(fileURL: file).saveTemplates(sampleTemplates)

        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
        let json = try #require(object as? [String: Any])
        #expect(Set(json.keys) == ["formatVersion", "templates"])
        #expect(json["formatVersion"] as? Int == 1)

        let template = try #require((json["templates"] as? [[String: Any]])?.first)
        #expect(Set(template.keys) == ["id", "name", "exercises"])
        #expect(template["id"] as? String == sampleTemplates[0].id.uuidString)
        #expect(template["name"] as? String == "Push Day")

        let entry = try #require((template["exercises"] as? [[String: Any]])?.first)
        #expect(Set(entry.keys) == ["id", "exercise", "restDuration"])
        #expect(entry["id"] as? String == sampleTemplates[0].exercises[0].id.uuidString)
        #expect(entry["restDuration"] as? Double == 90)

        let exercise = try #require(entry["exercise"] as? [String: String])
        #expect(exercise == ["id": bench.id, "name": bench.name])
    }

    /// A literal version 1 file. Every later version of the app must still decode it. The
    /// second entry has no `restDuration`.
    @Test func version1FileStillDecodes() throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let json = """
            {
              "formatVersion": 1,
              "templates": [
                {
                  "id": "A1B2C3D4-0000-4000-8000-000000000001",
                  "name": "Push Day",
                  "exercises": [
                    {
                      "id": "A1B2C3D4-0000-4000-8000-000000000002",
                      "exercise": { "id": "bench-press", "name": "Bench Press" },
                      "restDuration": 90
                    },
                    {
                      "id": "A1B2C3D4-0000-4000-8000-000000000003",
                      "exercise": { "id": "custom-6f1c1c1e-0a53-4c58-9d8b-0d7a3f6f2b10", "name": "Hack Squat" }
                    }
                  ]
                }
              ]
            }
            """
        try Data(json.utf8).write(to: file)

        let templates = try FileTemplateStorage(fileURL: file).loadTemplates()

        try #require(templates.count == 1)
        let template = templates[0]
        #expect(template.id.uuidString == "A1B2C3D4-0000-4000-8000-000000000001")
        #expect(template.name == "Push Day")
        #expect(template.exercises.map(\.id.uuidString) == [
            "A1B2C3D4-0000-4000-8000-000000000002",
            "A1B2C3D4-0000-4000-8000-000000000003",
        ])
        #expect(template.exercises.map(\.exercise) == [bench, hackSquat])
        #expect(template.exercises.map(\.restDuration) == [90, nil])
    }

    /// The last two are partial: a template with no `exercises`, and an entry with no `exercise`.
    @Test(arguments: [
        "not json",
        "",
        #"{"formatVersion": 1}"#,
        #"{"templates": []}"#,
        #"{"formatVersion": 1, "templates": [{"id": "A1B2C3D4-0000-4000-8000-000000000001", "name": "Push Day"}]}"#,
        """
        {"formatVersion": 1, "templates": [{"id": "A1B2C3D4-0000-4000-8000-000000000001", "name": "Push Day",
        "exercises": [{"id": "A1B2C3D4-0000-4000-8000-000000000002"}]}]}
        """,
    ])
    func corruptFileThrowsAndIsLeftUnchanged(contents: String) throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let corrupt = Data(contents.utf8)
        try corrupt.write(to: file)

        #expect(throws: (any Error).self) {
            try FileTemplateStorage(fileURL: file).loadTemplates()
        }
        #expect(try Data(contentsOf: file) == corrupt)
    }

    /// The contents don't match version 1, so this also checks the version is read first.
    @Test func newerFormatVersionThrowsAndIsLeftUnchanged() throws {
        let (folder, file) = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let newer = Data(#"{"formatVersion": 2, "templates": {}}"#.utf8)
        try newer.write(to: file)

        #expect(throws: TemplateStorageError.unsupportedFormatVersion(2)) {
            try FileTemplateStorage(fileURL: file).loadTemplates()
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
        let storage = FileTemplateStorage(fileURL: file)
        try storage.saveTemplates(sampleTemplates)
        let saved = try Data(contentsOf: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folderPath)

        #expect(throws: (any Error).self) {
            try storage.saveTemplates([])
        }
        #expect(try Data(contentsOf: file) == saved)
    }
}
