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
        #expect(viewModel.canChangeExercises)
        #expect(viewModel.loadErrorMessage == nil)
        #expect(viewModel.changeErrorMessage == nil)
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
        #expect(!viewModel.canChangeExercises)
    }

    @Test func createAfterFailedLoadNeverSaves() {
        let storage = FailingExerciseStorage(loadFails: true)
        let viewModel = ExerciseCatalogueViewModel(storage: storage)

        #expect(viewModel.createExercise(name: "Smith Squat") == nil)

        #expect(storage.saveCallCount == 0)
        #expect(viewModel.availableExercises == ExerciseType.defaults)
        #expect(viewModel.changeErrorMessage != nil)
    }

    @Test(arguments: Change.allCases)
    func changeAfterFailedLoadNeverSaves(change: Change) {
        let storage = FailingExerciseStorage(customExercises: [hackSquat, archivedRow], loadFails: true)
        let viewModel = ExerciseCatalogueViewModel(storage: storage)

        #expect(!apply(change, to: viewModel))

        #expect(storage.saveCallCount == 0)
        #expect(viewModel.availableExercises == ExerciseType.defaults)
        #expect(viewModel.changeErrorMessage == viewModel.loadErrorMessage)
    }

    @Test func customListsLeaveOutBuiltIns() {
        let storage = InMemoryExerciseStorage(customExercises: [hackSquat, archivedRow])
        let viewModel = ExerciseCatalogueViewModel(storage: storage)
        #expect(viewModel.activeCustomExercises == [hackSquat.exercise])
        #expect(viewModel.archivedExercises == [archivedRow.exercise])
    }

    @Test func currentVersionIncludesArchivedExercisesAndKeepsUnknownOnes() {
        let storage = InMemoryExerciseStorage(customExercises: [hackSquat, archivedRow])
        let viewModel = ExerciseCatalogueViewModel(storage: storage)
        let unknown = ExerciseType(id: "custom-unknown", name: "Sled Push")

        #expect(viewModel.currentVersion(of: ExerciseType(id: hackSquat.id, name: "Old")) == hackSquat.exercise)
        #expect(viewModel.currentVersion(of: ExerciseType(id: archivedRow.id, name: "Old")) == archivedRow.exercise)
        #expect(viewModel.currentVersion(of: unknown) == unknown)
    }

    // MARK: - Creating

    @Test func createSavesAndReturnsTheExercise() throws {
        let storage = InMemoryExerciseStorage(customExercises: [hackSquat, archivedRow])
        let viewModel = ExerciseCatalogueViewModel(storage: storage)

        let created = try #require(viewModel.createExercise(name: "  Smith   Squat "))

        #expect(created.name == "Smith Squat")
        #expect(viewModel.availableExercises.last == created)
        #expect(viewModel.changeErrorMessage == nil)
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
        #expect(viewModel.changeErrorMessage != nil)
    }

    /// One failed save doesn't turn saving off, and the undone exercise doesn't hold its name.
    @Test func sameNameCanBeCreatedAfterFailedSave() throws {
        let storage = FailingExerciseStorage(customExercises: [hackSquat], saveFails: true)
        let viewModel = ExerciseCatalogueViewModel(storage: storage)
        #expect(viewModel.createExercise(name: "Smith Squat") == nil)

        storage.saveFails = false
        let created = try #require(viewModel.createExercise(name: "Smith Squat"))

        #expect(storage.customExercises == [hackSquat, CustomExercise(exercise: created)])
        #expect(viewModel.changeErrorMessage == nil)
    }

    // MARK: - Name errors

    /// "Hack Squat" is custom, "Bench Press" built-in and "Cable Row" archived.
    @Test(arguments: ["", "   ", "hack squat", "bench press", "cable row"])
    func invalidNameShowsErrorAndSavesNothing(name: String) {
        let storage = FailingExerciseStorage(customExercises: [hackSquat, archivedRow])
        let viewModel = ExerciseCatalogueViewModel(storage: storage)

        #expect(viewModel.createExercise(name: name) == nil)

        #expect(viewModel.changeErrorMessage != nil)
        #expect(storage.saveCallCount == 0)
        #expect(viewModel.availableExercises == ExerciseType.defaults + [hackSquat.exercise])
    }

    @Test func eachNameErrorHasItsOwnMessage() throws {
        let storage = InMemoryExerciseStorage(customExercises: [hackSquat, archivedRow])
        let viewModel = ExerciseCatalogueViewModel(storage: storage)

        var messages: Set<String> = []
        for name in ["", "Hack Squat", "Cable Row"] {
            #expect(viewModel.createExercise(name: name) == nil)
            messages.insert(try #require(viewModel.changeErrorMessage))
        }
        #expect(messages.count == 3)
    }

    @Test func clearChangeErrorRemovesOnlyTheChangeError() {
        let viewModel = ExerciseCatalogueViewModel(storage: FailingExerciseStorage(loadFails: true))
        _ = viewModel.createExercise(name: "Smith Squat")
        #expect(viewModel.changeErrorMessage != nil)

        viewModel.clearChangeError()

        #expect(viewModel.changeErrorMessage == nil)
        #expect(viewModel.loadErrorMessage != nil)
    }

    // MARK: - Renaming, archiving and restoring

    /// A change to a saved exercise, so one test can cover all three.
    enum Change: CaseIterable {
        case rename, archive, restore
    }

    /// Renames or archives "Hack Squat", or restores "Cable Row". Returns whether it was saved.
    func apply(_ change: Change, to viewModel: ExerciseCatalogueViewModel) -> Bool {
        switch change {
        case .rename: viewModel.renameExercise(id: hackSquat.id, to: "Pendulum Squat")
        case .archive: viewModel.archiveExercise(id: hackSquat.id)
        case .restore: viewModel.restoreExercise(id: archivedRow.id) != nil
        }
    }

    @Test func renameSavesTheCleanedName() {
        let storage = InMemoryExerciseStorage(customExercises: [hackSquat, archivedRow])
        let viewModel = ExerciseCatalogueViewModel(storage: storage)

        #expect(viewModel.renameExercise(id: hackSquat.id, to: "  Pendulum   Squat "))

        let renamed = ExerciseType(id: hackSquat.id, name: "Pendulum Squat")
        #expect(viewModel.activeCustomExercises == [renamed])
        #expect(storage.loadCustomExercises() == [CustomExercise(exercise: renamed), archivedRow])
        #expect(viewModel.changeErrorMessage == nil)
    }

    @Test func archiveSavesAndHidesTheExercise() {
        let storage = InMemoryExerciseStorage(customExercises: [hackSquat, archivedRow])
        let viewModel = ExerciseCatalogueViewModel(storage: storage)

        #expect(viewModel.archiveExercise(id: hackSquat.id))

        #expect(viewModel.availableExercises == ExerciseType.defaults)
        #expect(viewModel.archivedExercises == [hackSquat.exercise, archivedRow.exercise])
        let archivedSquat = CustomExercise(exercise: hackSquat.exercise, isArchived: true)
        #expect(storage.loadCustomExercises() == [archivedSquat, archivedRow])
    }

    @Test func restoreSavesAndReturnsTheExercise() {
        let storage = InMemoryExerciseStorage(customExercises: [hackSquat, archivedRow])
        let viewModel = ExerciseCatalogueViewModel(storage: storage)

        #expect(viewModel.restoreExercise(id: archivedRow.id) == archivedRow.exercise)

        #expect(viewModel.availableExercises == ExerciseType.defaults + [hackSquat.exercise, archivedRow.exercise])
        #expect(viewModel.archivedExercises.isEmpty)
        #expect(storage.loadCustomExercises() == [hackSquat, CustomExercise(exercise: archivedRow.exercise)])
    }

    /// Names are never checked on restore (ADR-019). Two exercises can end up with one name:
    /// a later release may add it as a built-in, and loaded names are kept as they are.
    @Test(arguments: ["Bench Press", "Hack Squat"])
    func restoreWorksWhenTheNameIsNowUsed(name: String) {
        let archived = ExerciseType(id: "custom-archived", name: name)
        let storage = InMemoryExerciseStorage(
            customExercises: [hackSquat, CustomExercise(exercise: archived, isArchived: true)]
        )
        let viewModel = ExerciseCatalogueViewModel(storage: storage)

        #expect(viewModel.restoreExercise(id: archived.id) == archived)

        #expect(viewModel.availableExercises == ExerciseType.defaults + [hackSquat.exercise, archived])
        #expect(storage.loadCustomExercises() == [hackSquat, CustomExercise(exercise: archived)])
        #expect(viewModel.changeErrorMessage == nil)
    }

    @Test(arguments: Change.allCases)
    func failedSaveLeavesTheCatalogueUnchanged(change: Change) {
        let storage = FailingExerciseStorage(customExercises: [hackSquat, archivedRow], saveFails: true)
        let viewModel = ExerciseCatalogueViewModel(storage: storage)

        #expect(!apply(change, to: viewModel))

        #expect(storage.saveCallCount == 1)
        #expect(viewModel.activeCustomExercises == [hackSquat.exercise])
        #expect(viewModel.archivedExercises == [archivedRow.exercise])
        #expect(viewModel.availableExercises == ExerciseType.defaults + [hackSquat.exercise])
        #expect(viewModel.changeErrorMessage != nil)
    }

    /// One failed save doesn't turn saving off.
    @Test(arguments: Change.allCases)
    func changeWorksAfterFailedSave(change: Change) {
        let storage = FailingExerciseStorage(customExercises: [hackSquat, archivedRow], saveFails: true)
        let viewModel = ExerciseCatalogueViewModel(storage: storage)
        #expect(!apply(change, to: viewModel))

        storage.saveFails = false

        #expect(apply(change, to: viewModel))
        #expect(storage.customExercises != [hackSquat, archivedRow])
        #expect(viewModel.changeErrorMessage == nil)
    }

    /// The catalogue shows the old state until the save succeeds.
    @Test(arguments: Change.allCases)
    func changeIsNotShownUntilSaved(change: Change) {
        let storage = FailingExerciseStorage(customExercises: [hackSquat, archivedRow])
        let viewModel = ExerciseCatalogueViewModel(storage: storage)
        var activeDuringSave: [ExerciseType]?
        var archivedDuringSave: [ExerciseType]?
        storage.onSave = {
            activeDuringSave = viewModel.activeCustomExercises
            archivedDuringSave = viewModel.archivedExercises
        }

        #expect(apply(change, to: viewModel))

        #expect(activeDuringSave == [hackSquat.exercise])
        #expect(archivedDuringSave == [archivedRow.exercise])
    }

    @Test(arguments: ["bench-press", "custom-unknown"])
    func changesIgnoreBuiltInAndUnknownIDs(id: String) {
        let storage = FailingExerciseStorage(customExercises: [hackSquat, archivedRow])
        let viewModel = ExerciseCatalogueViewModel(storage: storage)

        #expect(!viewModel.renameExercise(id: id, to: "Pendulum Squat"))
        #expect(!viewModel.archiveExercise(id: id))
        #expect(viewModel.restoreExercise(id: id) == nil)

        #expect(storage.saveCallCount == 0)
        #expect(viewModel.availableExercises == ExerciseType.defaults + [hackSquat.exercise])
    }

    /// "Bench Press" is built-in and "Cable Row" archived. Renaming never offers a restore.
    @Test(arguments: ["  ", "bench press", "cable row"])
    func invalidRenameShowsErrorAndSavesNothing(name: String) {
        let storage = FailingExerciseStorage(customExercises: [hackSquat, archivedRow])
        let viewModel = ExerciseCatalogueViewModel(storage: storage)

        #expect(!viewModel.renameExercise(id: hackSquat.id, to: name))

        #expect(viewModel.changeErrorMessage != nil)
        #expect(viewModel.exerciseToRestore == nil)
        #expect(storage.saveCallCount == 0)
        #expect(viewModel.activeCustomExercises == [hackSquat.exercise])
    }

    /// The workout holds its own copy of the exercise (ADR-007), so sets can still be logged.
    @Test func archivingDoesNotAffectAWorkoutUsingTheExercise() throws {
        let viewModel = ExerciseCatalogueViewModel(storage: InMemoryExerciseStorage(customExercises: [hackSquat]))
        let workoutStorage = InMemoryWorkoutStorage()
        let workouts = WorkoutViewModel(
            storage: workoutStorage,
            repCounter: FakeRepCounter(),
            restAlert: FakeRestAlert(),
            settings: makeTestSettings()
        )
        workouts.startWorkout()
        workouts.addExercise(hackSquat.exercise)
        let workoutBefore = try #require(workouts.activeWorkout)

        #expect(viewModel.archiveExercise(id: hackSquat.id))
        #expect(workouts.activeWorkout == workoutBefore)
        #expect(workoutStorage.loadWorkouts() == [workoutBefore])

        workouts.setDraft.weightText = "135"
        workouts.setDraft.repsText = "8"
        workouts.completeSet()
        let exercise = try #require(workouts.activeWorkout?.exercises.first)
        #expect(exercise.exercise == hackSquat.exercise)
        #expect(exercise.sets.map(\.reps) == [8])
    }

    // MARK: - Offering to restore

    @Test func createOffersTheArchivedExerciseWithThatName() {
        let storage = InMemoryExerciseStorage(customExercises: [hackSquat, archivedRow])
        let viewModel = ExerciseCatalogueViewModel(storage: storage)

        #expect(viewModel.createExercise(name: "cable row") == nil)
        #expect(viewModel.exerciseToRestore == archivedRow.exercise)

        #expect(viewModel.restoreExercise(id: archivedRow.id) == archivedRow.exercise)
        #expect(viewModel.exerciseToRestore == nil)
        #expect(viewModel.changeErrorMessage == nil)
    }

    /// The name is already in the picker, so there is nothing to restore.
    @Test(arguments: ["", "Hack Squat", "Bench Press"])
    func otherNameErrorsRemoveTheOffer(name: String) {
        let storage = InMemoryExerciseStorage(customExercises: [hackSquat, archivedRow])
        let viewModel = ExerciseCatalogueViewModel(storage: storage)
        _ = viewModel.createExercise(name: "Cable Row")
        #expect(viewModel.exerciseToRestore != nil)

        #expect(viewModel.createExercise(name: name) == nil)

        #expect(viewModel.exerciseToRestore == nil)
    }

    /// The offer stays after a failed save, so the user can try again.
    @Test func failedRestoreKeepsTheOffer() {
        let storage = FailingExerciseStorage(customExercises: [archivedRow], saveFails: true)
        let viewModel = ExerciseCatalogueViewModel(storage: storage)
        _ = viewModel.createExercise(name: "Cable Row")

        #expect(viewModel.restoreExercise(id: archivedRow.id) == nil)

        #expect(viewModel.exerciseToRestore == archivedRow.exercise)
        #expect(viewModel.changeErrorMessage != nil)
    }

    @Test func clearChangeErrorRemovesTheOffer() {
        let viewModel = ExerciseCatalogueViewModel(storage: InMemoryExerciseStorage(customExercises: [archivedRow]))
        _ = viewModel.createExercise(name: "Cable Row")
        #expect(viewModel.exerciseToRestore != nil)

        viewModel.clearChangeError()

        #expect(viewModel.exerciseToRestore == nil)
        #expect(viewModel.changeErrorMessage == nil)
    }
}
