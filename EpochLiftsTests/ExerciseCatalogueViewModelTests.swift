import Testing
import WorkoutCore
@testable import EpochLifts

@MainActor
struct ExerciseCatalogueViewModelTests {

    let hackSquat = CustomExercise(exercise: ExerciseType(id: "custom-hack-squat", name: "Hack Squat"))
    let archivedRow = CustomExercise(
        exercise: ExerciseType(id: "custom-cable-row", name: "Cable Row"),
        isArchived: true
    )

    // MARK: - Loading

    @Test func startsWithBuiltInsWhenNothingIsSaved() {
        let viewModel = ExerciseCatalogueViewModel(storage: InMemoryExerciseStorage())
        #expect(viewModel.availableExercises == ExerciseType.defaults)
        #expect(viewModel.canCreateExercises)
        #expect(viewModel.loadErrorMessage == nil)
        #expect(viewModel.createErrorMessage == nil)
    }

    @Test func loadsCustomExercisesAndHidesArchivedOnes() {
        let storage = InMemoryExerciseStorage(customExercises: [hackSquat, archivedRow])
        let viewModel = ExerciseCatalogueViewModel(storage: storage)
        #expect(viewModel.availableExercises == ExerciseType.defaults + [hackSquat.exercise])
    }

    @Test func failedLoadKeepsBuiltInsAndShowsError() {
        let viewModel = ExerciseCatalogueViewModel(storage: FailingExerciseStorage(loadFails: true))
        #expect(viewModel.availableExercises == ExerciseType.defaults)
        #expect(viewModel.loadErrorMessage != nil)
        #expect(!viewModel.canCreateExercises)
    }

    @Test func createAfterFailedLoadNeverSaves() {
        let storage = FailingExerciseStorage(loadFails: true)
        let viewModel = ExerciseCatalogueViewModel(storage: storage)

        #expect(viewModel.createExercise(name: "Smith Squat") == nil)

        #expect(storage.saveCallCount == 0)
        #expect(viewModel.availableExercises == ExerciseType.defaults)
        #expect(viewModel.createErrorMessage != nil)
    }

    // MARK: - Creating

    @Test func createSavesAndReturnsTheExercise() throws {
        let storage = InMemoryExerciseStorage(customExercises: [hackSquat, archivedRow])
        let viewModel = ExerciseCatalogueViewModel(storage: storage)

        let created = try #require(viewModel.createExercise(name: "  Smith   Squat "))

        #expect(created.name == "Smith Squat")
        #expect(viewModel.availableExercises.last == created)
        #expect(viewModel.createErrorMessage == nil)
        #expect(storage.loadCustomExercises() == [hackSquat, archivedRow, CustomExercise(exercise: created)])
    }

    /// The picker must never show an exercise that isn't saved yet (ADR-019).
    @Test func exerciseIsNotAvailableUntilSaved() throws {
        let storage = FailingExerciseStorage()
        let viewModel = ExerciseCatalogueViewModel(storage: storage)
        var availableDuringSave: [ExerciseType]?
        storage.onSave = { availableDuringSave = viewModel.availableExercises }

        let created = try #require(viewModel.createExercise(name: "Smith Squat"))

        #expect(availableDuringSave == ExerciseType.defaults)
        #expect(viewModel.availableExercises == ExerciseType.defaults + [created])
    }

    @Test func failedSaveIsUndoneAndShowsError() {
        let storage = FailingExerciseStorage(customExercises: [hackSquat], saveFails: true)
        let viewModel = ExerciseCatalogueViewModel(storage: storage)

        #expect(viewModel.createExercise(name: "Smith Squat") == nil)

        #expect(storage.saveCallCount == 1)
        #expect(viewModel.availableExercises == ExerciseType.defaults + [hackSquat.exercise])
        #expect(viewModel.createErrorMessage != nil)
    }

    /// One failed save doesn't turn saving off, and the undone exercise doesn't hold its name.
    @Test func sameNameCanBeCreatedAfterFailedSave() throws {
        let storage = FailingExerciseStorage(customExercises: [hackSquat], saveFails: true)
        let viewModel = ExerciseCatalogueViewModel(storage: storage)
        #expect(viewModel.createExercise(name: "Smith Squat") == nil)

        storage.saveFails = false
        let created = try #require(viewModel.createExercise(name: "Smith Squat"))

        #expect(storage.customExercises == [hackSquat, CustomExercise(exercise: created)])
        #expect(viewModel.createErrorMessage == nil)
    }

    // MARK: - Name errors

    /// "Hack Squat" is custom, "Bench Press" built-in and "Cable Row" archived.
    @Test(arguments: ["", "   ", "hack squat", "bench press", "cable row"])
    func invalidNameShowsErrorAndSavesNothing(name: String) {
        let storage = FailingExerciseStorage(customExercises: [hackSquat, archivedRow])
        let viewModel = ExerciseCatalogueViewModel(storage: storage)

        #expect(viewModel.createExercise(name: name) == nil)

        #expect(viewModel.createErrorMessage != nil)
        #expect(storage.saveCallCount == 0)
        #expect(viewModel.availableExercises == ExerciseType.defaults + [hackSquat.exercise])
    }

    @Test func eachNameErrorHasItsOwnMessage() throws {
        let storage = InMemoryExerciseStorage(customExercises: [hackSquat, archivedRow])
        let viewModel = ExerciseCatalogueViewModel(storage: storage)

        var messages: Set<String> = []
        for name in ["", "Hack Squat", "Cable Row"] {
            #expect(viewModel.createExercise(name: name) == nil)
            messages.insert(try #require(viewModel.createErrorMessage))
        }
        #expect(messages.count == 3)
    }

    @Test func clearCreateErrorRemovesOnlyTheCreateError() {
        let viewModel = ExerciseCatalogueViewModel(storage: FailingExerciseStorage(loadFails: true))
        _ = viewModel.createExercise(name: "Smith Squat")
        #expect(viewModel.createErrorMessage != nil)

        viewModel.clearCreateError()

        #expect(viewModel.createErrorMessage == nil)
        #expect(viewModel.loadErrorMessage != nil)
    }
}
