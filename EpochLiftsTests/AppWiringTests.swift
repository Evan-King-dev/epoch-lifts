import Foundation
import Testing
import WorkoutCore
@testable import EpochLifts

/// Tests for the composition root in `EpochLiftsApp`.
@MainActor
struct AppWiringTests {

    @Test func defaultStorageFolderIsApplicationSupport() {
        #expect(EpochLiftsApp.defaultStorageFolder.lastPathComponent == "Application Support")
    }

    /// Starts from a folder that doesn't exist yet, like Application Support on a fresh install.
    @Test func workoutsAreSavedToWorkoutsJSONAndReloaded() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(!FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))

        let viewModel = EpochLiftsApp.makeWorkoutViewModel(storageFolder: folder)
        viewModel.startWorkout()
        let workoutID = try #require(viewModel.activeWorkout?.id)

        let fileURL = folder.appending(path: "workouts.json")
        #expect(FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)))

        let reloaded = EpochLiftsApp.makeWorkoutViewModel(storageFolder: folder)
        #expect(reloaded.activeWorkout?.id == workoutID)
    }

    @Test func createdExerciseIsSavedToExercisesJSONAndReloaded() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }

        let viewModel = EpochLiftsApp.makeExerciseCatalogueViewModel(storageFolder: folder)
        let created = try #require(viewModel.createExercise(name: "Smith Squat"))

        let fileURL = folder.appending(path: "exercises.json")
        #expect(FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)))

        let reloaded = EpochLiftsApp.makeExerciseCatalogueViewModel(storageFolder: folder)
        #expect(reloaded.availableExercises.last == created)
    }

    @Test func createdTemplateIsSavedToTemplatesJSONAndReloaded() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }

        let viewModel = EpochLiftsApp.makeTemplateListViewModel(storageFolder: folder, currentVersion: { $0 })
        #expect(viewModel.createTemplate(name: "Push Day", from: Self.endedWorkout))

        let fileURL = folder.appending(path: "templates.json")
        #expect(FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)))

        let reloaded = EpochLiftsApp.makeTemplateListViewModel(storageFolder: folder, currentVersion: { $0 })
        #expect(reloaded.templates == viewModel.templates)
    }

    // MARK: - The three files fail independently (ADR-019, ADR-020)

    @Test func unreadableTemplatesFileDoesNotAffectWorkoutsOrExercises() throws {
        let folder = try makeFolder(withUnreadableFile: "templates.json")
        defer { try? FileManager.default.removeItem(at: folder) }

        let templateList = EpochLiftsApp.makeTemplateListViewModel(storageFolder: folder, currentVersion: { $0 })
        let exerciseCatalogue = EpochLiftsApp.makeExerciseCatalogueViewModel(storageFolder: folder)
        let workouts = EpochLiftsApp.makeWorkoutViewModel(storageFolder: folder)
        #expect(templateList.loadErrorMessage != nil)
        #expect(exerciseCatalogue.loadErrorMessage == nil)
        #expect(workouts.storageErrorMessage == nil)

        #expect(!templateList.createTemplate(name: "Push Day", from: Self.endedWorkout))
        let created = try #require(exerciseCatalogue.createExercise(name: "Smith Squat"))
        workouts.startWorkout(with: planned([created]))
        #expect(workouts.storageErrorMessage == nil)

        let reloadedWorkouts = EpochLiftsApp.makeWorkoutViewModel(storageFolder: folder)
        #expect(reloadedWorkouts.activeWorkout?.exercises.map(\.exercise) == [created])
        let reloadedCatalogue = EpochLiftsApp.makeExerciseCatalogueViewModel(storageFolder: folder)
        #expect(reloadedCatalogue.activeCustomExercises == [created])
        #expect(try Data(contentsOf: folder.appending(path: "templates.json")) == Self.unreadableData)
    }

    /// Templates work from their own copies of the exercises.
    @Test(arguments: ["exercises.json", "workouts.json"])
    func unreadableOtherFileDoesNotAffectTemplates(fileName: String) throws {
        let folder = try makeFolder(withUnreadableFile: fileName)
        defer { try? FileManager.default.removeItem(at: folder) }

        let exerciseCatalogue = EpochLiftsApp.makeExerciseCatalogueViewModel(storageFolder: folder)
        let templateList = EpochLiftsApp.makeTemplateListViewModel(
            storageFolder: folder,
            currentVersion: { exerciseCatalogue.currentVersion(of: $0) }
        )
        #expect(templateList.loadErrorMessage == nil)

        #expect(templateList.createTemplate(name: "Push Day", from: Self.endedWorkout))

        let template = try #require(templateList.templates.first)
        #expect(templateList.plannedExercises(in: template) == planned(Self.endedWorkout.exercises.map(\.exercise)))
        #expect(try Data(contentsOf: folder.appending(path: fileName)) == Self.unreadableData)
    }

    @Test func unreadableExercisesFileDoesNotAffectWorkouts() throws {
        let folder = try makeFolder(withUnreadableFile: "exercises.json")
        defer { try? FileManager.default.removeItem(at: folder) }

        let exerciseCatalogue = EpochLiftsApp.makeExerciseCatalogueViewModel(storageFolder: folder)
        let workouts = EpochLiftsApp.makeWorkoutViewModel(storageFolder: folder)
        #expect(exerciseCatalogue.loadErrorMessage != nil)
        #expect(workouts.storageErrorMessage == nil)

        #expect(exerciseCatalogue.createExercise(name: "Smith Squat") == nil)
        workouts.startWorkout()
        workouts.addExercise(try #require(exerciseCatalogue.availableExercises.first))
        #expect(workouts.storageErrorMessage == nil)

        let reloaded = EpochLiftsApp.makeWorkoutViewModel(storageFolder: folder)
        #expect(reloaded.activeWorkout?.exercises.count == 1)
        #expect(try Data(contentsOf: folder.appending(path: "exercises.json")) == Self.unreadableData)
    }

    @Test func unreadableWorkoutsFileDoesNotAffectExercises() throws {
        let folder = try makeFolder(withUnreadableFile: "workouts.json")
        defer { try? FileManager.default.removeItem(at: folder) }

        let workouts = EpochLiftsApp.makeWorkoutViewModel(storageFolder: folder)
        let exerciseCatalogue = EpochLiftsApp.makeExerciseCatalogueViewModel(storageFolder: folder)
        #expect(workouts.storageErrorMessage != nil)
        #expect(exerciseCatalogue.loadErrorMessage == nil)

        #expect(exerciseCatalogue.createExercise(name: "Smith Squat") != nil)
        #expect(try Data(contentsOf: folder.appending(path: "workouts.json")) == Self.unreadableData)
    }

    // MARK: - What a failed load shows (ADR-008)

    /// Only the file that couldn't be loaded shows a message, and it is never written to. The
    /// other two can still be changed and saved.
    @Test(arguments: StoredFile.allCases, LoadFailure.allCases)
    func failedLoadShowsItsOwnMessageAndTurnsOffOnlyItsOwnSaving(file: StoredFile, failure: LoadFailure) throws {
        let data = file.data(for: failure)
        let folder = try makeFolder(with: data, in: file.rawValue)
        defer { try? FileManager.default.removeItem(at: folder) }

        let workouts = EpochLiftsApp.makeWorkoutViewModel(storageFolder: folder)
        let exerciseCatalogue = EpochLiftsApp.makeExerciseCatalogueViewModel(storageFolder: folder)
        let templateList = EpochLiftsApp.makeTemplateListViewModel(storageFolder: folder, currentVersion: { $0 })
        let message = file.message(for: failure)
        #expect(workouts.storageErrorMessage == (file == .workouts ? message : nil))
        #expect(exerciseCatalogue.loadErrorMessage == (file == .exercises ? message : nil))
        #expect(templateList.loadErrorMessage == (file == .templates ? message : nil))

        workouts.startWorkout()
        let exercise = exerciseCatalogue.createExercise(name: "Smith Squat")
        let isTemplateCreated = templateList.createTemplate(name: "Push Day", from: Self.endedWorkout)

        #expect(workouts.storageErrorMessage == (file == .workouts ? message : nil))
        #expect((exercise == nil) == (file == .exercises))
        #expect(exerciseCatalogue.changeErrorMessage == (file == .exercises ? message : nil))
        #expect(isTemplateCreated == (file != .templates))
        #expect(templateList.changeErrorMessage == (file == .templates ? message : nil))
        #expect(try Data(contentsOf: folder.appending(path: file.rawValue)) == data)

        for otherFile in StoredFile.allCases where otherFile != file {
            let url = folder.appending(path: otherFile.rawValue)
            #expect(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
        }
    }

    enum LoadFailure: CaseIterable {
        case unreadable, newerVersion
    }

    enum StoredFile: String, CaseIterable {
        case workouts = "workouts.json"
        case exercises = "exercises.json"
        case templates = "templates.json"

        func data(for failure: LoadFailure) -> Data {
            switch failure {
            case .unreadable: Data("not json".utf8)
            case .newerVersion: Data(#"{"formatVersion": 99, "contents": "unknown"}"#.utf8)
            }
        }

        func message(for failure: LoadFailure) -> String {
            switch (self, failure) {
            case (.workouts, .unreadable):
                "Your saved workouts couldn't be read. New changes won't be saved."
            case (.workouts, .newerVersion):
                "Your saved workouts are from a newer version of the app. Update the app to see them. New changes won't be saved."
            case (.exercises, .unreadable):
                "Your custom exercises couldn't be read, so they can't be created or changed. Built-in exercises still work."
            case (.exercises, .newerVersion):
                "Your custom exercises are from a newer version of the app. Update the app to see them. They can't be created or changed. Built-in exercises still work."
            case (.templates, .unreadable):
                "Your templates couldn't be read, so they can't be created, changed or deleted. Workouts and exercises still work."
            case (.templates, .newerVersion):
                "Your templates are from a newer version of the app. Update the app to see them. They can't be created, changed or deleted. Workouts and exercises still work."
            }
        }
    }

    /// An ended workout with a custom exercise that no catalogue in these tests holds.
    private static let endedWorkout = Workout(
        startedAt: Date(timeIntervalSince1970: 1_800_000_000),
        endedAt: Date(timeIntervalSince1970: 1_800_001_200),
        exercises: [LoggedExercise(exercise: ExerciseType(id: "custom-hack-squat", name: "Hack Squat"))]
    )

    private static let unreadableData = Data("not json".utf8)

    /// A new temporary folder holding one file that can't be decoded.
    private func makeFolder(withUnreadableFile fileName: String) throws -> URL {
        try makeFolder(with: Self.unreadableData, in: fileName)
    }

    /// A new temporary folder holding one file with this data.
    private func makeFolder(with data: Data, in fileName: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appending(path: fileName))
        return folder
    }
}
