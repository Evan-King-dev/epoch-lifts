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

    /// An ended workout with a custom exercise that no catalogue in these tests holds.
    private static let endedWorkout = Workout(
        startedAt: Date(timeIntervalSince1970: 1_800_000_000),
        endedAt: Date(timeIntervalSince1970: 1_800_001_200),
        exercises: [LoggedExercise(exercise: ExerciseType(id: "custom-hack-squat", name: "Hack Squat"))]
    )

    private static let unreadableData = Data("not json".utf8)

    /// A new temporary folder holding one file that can't be decoded.
    private func makeFolder(withUnreadableFile fileName: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Self.unreadableData.write(to: folder.appending(path: fileName))
        return folder
    }
}
