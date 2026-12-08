import Foundation
import Testing
import WorkoutCore
@testable import EpochLifts

/// Tests for editing saved sets.
@MainActor
struct WorkoutViewModelEditTests: WorkoutViewModelTestSupport {

    // MARK: - Editing saved sets

    @Test func beginEditFillsBoxesFromSavedSet() throws {
        let past = pastWorkout(reps: [5])
        let viewModel = makeViewModel(storage: InMemoryWorkoutStorage(workouts: [past]))
        let set = past.exercises[0].sets[0]

        viewModel.beginEdit(setID: set.id)

        #expect(viewModel.editingSet == set)
        #expect(viewModel.editDraft.weightText == "135")
        #expect(viewModel.editDraft.repsText == "5")
        #expect(viewModel.editDraft.errorMessage == nil)
    }

    @Test func beginEditWithUnknownSetDoesNothing() {
        let viewModel = makeViewModel(storage: InMemoryWorkoutStorage(workouts: [pastWorkout(reps: [5])]))

        viewModel.beginEdit(setID: UUID())

        #expect(viewModel.editingSetID == nil)
        #expect(viewModel.editingSet == nil)
    }

    @Test func beginEditReplacesOpenEdit() {
        let past = pastWorkout(reps: [5, 4])
        let viewModel = makeViewModel(storage: InMemoryWorkoutStorage(workouts: [past]))
        viewModel.beginEdit(setID: past.exercises[0].sets[0].id)
        viewModel.editDraft.repsText = "99"

        viewModel.beginEdit(setID: past.exercises[0].sets[1].id)

        #expect(viewModel.editingSetID == past.exercises[0].sets[1].id)
        #expect(viewModel.editDraft.repsText == "4")
    }

    @Test func cancelEditChangesNothingAndDoesNotSave() throws {
        let storage = FailingWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)
        let setID = try logOneBenchSet(viewModel)
        let savesBefore = storage.saveCallCount

        viewModel.beginEdit(setID: setID)
        viewModel.editDraft.repsText = "8"
        viewModel.cancelEdit()

        #expect(viewModel.editingSetID == nil)
        #expect(viewModel.activeWorkout?.exercises[0].sets[0].reps == 5)
        #expect(storage.saveCallCount == savesBefore)
    }

    @Test func saveEditWithNoOpenEditDoesNothing() throws {
        let storage = FailingWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)
        _ = try logOneBenchSet(viewModel)
        let savesBefore = storage.saveCallCount

        viewModel.saveEdit()

        #expect(viewModel.activeWorkout?.exercises[0].sets[0].reps == 5)
        #expect(storage.saveCallCount == savesBefore)
    }

    @Test func validEditChangesWeightAndRepsOnlyAndSaves() throws {
        let storage = InMemoryWorkoutStorage()
        let viewModel = makeViewModel(storage: storage, counter: FakeRepCounter(sourceType: .watch))
        let setID = try logOneBenchSet(viewModel)
        let original = try #require(viewModel.activeWorkout?.exercises[0].sets[0])

        viewModel.beginEdit(setID: setID)
        viewModel.editDraft.weightText = "140"
        viewModel.editDraft.repsText = "6"
        viewModel.saveEdit()

        let edited = try #require(viewModel.activeWorkout?.exercises[0].sets[0])
        #expect(edited.weightLb == 140)
        #expect(edited.reps == 6)
        #expect(edited.id == original.id)
        #expect(edited.completedAt == original.completedAt)
        #expect(edited.repSource == .watch)
        #expect(viewModel.editingSetID == nil)
        #expect(makeViewModel(storage: storage).workouts == viewModel.workouts)
    }

    @Test func saveEditWithUnchangedValuesStillSaves() throws {
        let storage = FailingWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)
        let setID = try logOneBenchSet(viewModel)
        let savesBefore = storage.saveCallCount

        viewModel.beginEdit(setID: setID)
        viewModel.saveEdit()

        #expect(storage.saveCallCount == savesBefore + 1)
        #expect(viewModel.editingSetID == nil)
    }

    @Test(arguments: ["", "abc", "-5", "nan"])
    func invalidEditWeightIsRejected(weight: String) throws {
        let storage = FailingWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)
        let setID = try logOneBenchSet(viewModel)
        let savesBefore = storage.saveCallCount

        viewModel.beginEdit(setID: setID)
        viewModel.editDraft.weightText = weight
        viewModel.saveEdit()

        #expect(viewModel.editDraft.errorMessage != nil)
        #expect(viewModel.setDraft.errorMessage == nil)
        #expect(viewModel.editingSetID == setID)
        #expect(viewModel.activeWorkout?.exercises[0].sets[0].weightLb == 135)
        #expect(storage.saveCallCount == savesBefore)

        let exerciseID = try #require(viewModel.activeWorkout?.exercises[0].id)
        logSet(viewModel, exerciseID: exerciseID, weight: weight, reps: "5")
        #expect(viewModel.setDraft.errorMessage == viewModel.editDraft.errorMessage)
    }

    @Test(arguments: ["", "0", "-1", "2.5", "x"])
    func invalidEditRepsAreRejected(reps: String) throws {
        let storage = FailingWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)
        let setID = try logOneBenchSet(viewModel)
        let savesBefore = storage.saveCallCount

        viewModel.beginEdit(setID: setID)
        viewModel.editDraft.repsText = reps
        viewModel.saveEdit()

        #expect(viewModel.editDraft.errorMessage != nil)
        #expect(viewModel.setDraft.errorMessage == nil)
        #expect(viewModel.editingSetID == setID)
        #expect(viewModel.activeWorkout?.exercises[0].sets[0].reps == 5)
        #expect(storage.saveCallCount == savesBefore)

        let exerciseID = try #require(viewModel.activeWorkout?.exercises[0].id)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: reps)
        #expect(viewModel.setDraft.errorMessage == viewModel.editDraft.errorMessage)
    }

    @Test func editInPastWorkoutKeepsItEnded() {
        let past = pastWorkout(reps: [5])
        let storage = InMemoryWorkoutStorage(workouts: [past])
        let viewModel = makeViewModel(storage: storage)

        viewModel.beginEdit(setID: past.exercises[0].sets[0].id)
        viewModel.editDraft.repsText = "8"
        viewModel.saveEdit()

        let edited = viewModel.workout(id: past.id)
        #expect(edited?.exercises[0].sets[0].reps == 8)
        #expect(edited?.endedAt == past.endedAt)
        #expect(storage.loadWorkouts() == viewModel.workouts)
    }

    @Test func editAfterFailedLoadAppliesInMemoryAndNeverSaves() throws {
        let storage = FailingWorkoutStorage(loadFails: true)
        let viewModel = makeViewModel(storage: storage)
        let setID = try logOneBenchSet(viewModel)

        viewModel.beginEdit(setID: setID)
        viewModel.editDraft.repsText = "8"
        viewModel.saveEdit()

        #expect(viewModel.activeWorkout?.exercises[0].sets[0].reps == 8)
        #expect(viewModel.editingSetID == nil)
        #expect(storage.saveCallCount == 0)
    }

    @Test func saveFailureDuringEditKeepsChangeInMemory() throws {
        let storage = FailingWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)
        let setID = try logOneBenchSet(viewModel)

        storage.saveFails = true
        viewModel.beginEdit(setID: setID)
        viewModel.editDraft.repsText = "8"
        viewModel.saveEdit()

        #expect(viewModel.activeWorkout?.exercises[0].sets[0].reps == 8)
        #expect(viewModel.storageErrorMessage != nil)
        #expect(viewModel.editingSetID == nil)
    }

    @Test func editingLastSetLeavesOpenSetBoxesUnchanged() throws {
        let counter = FakeRepCounter()
        let viewModel = makeViewModel(counter: counter)
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")
        let setID = try #require(viewModel.activeWorkout?.exercises[0].sets.last?.id)
        viewModel.beginSet(for: exerciseID)
        let callsBefore = counter.calls

        viewModel.beginEdit(setID: setID)
        viewModel.editDraft.weightText = "225"
        viewModel.editDraft.repsText = "3"
        viewModel.saveEdit()

        #expect(viewModel.setPhase == .enteringReps(exerciseID: exerciseID))
        #expect(viewModel.setDraft.weightText == "135")
        #expect(viewModel.setDraft.repsText == "5")
        #expect(viewModel.setDraft.errorMessage == nil)
        #expect(counter.calls == callsBefore)
    }

    @Test func invalidSetLeavesOpenEditUnchanged() throws {
        let viewModel = makeViewModel()
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")
        let setID = try #require(viewModel.activeWorkout?.exercises[0].sets.last?.id)
        viewModel.beginEdit(setID: setID)
        viewModel.editDraft.repsText = "8"

        logSet(viewModel, exerciseID: exerciseID, weight: "abc", reps: "5")

        #expect(viewModel.setDraft.errorMessage != nil)
        #expect(viewModel.editDraft == SetDraft(weightText: "135", repsText: "8"))
        #expect(viewModel.editingSetID == setID)
    }

    @Test func nextSetPrefillsFromEditedSet() throws {
        let viewModel = makeViewModel()
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")
        let setID = try #require(viewModel.activeWorkout?.exercises[0].sets.last?.id)

        viewModel.beginEdit(setID: setID)
        viewModel.editDraft.weightText = "225"
        viewModel.editDraft.repsText = "3"
        viewModel.saveEdit()
        viewModel.beginSet(for: exerciseID)

        #expect(viewModel.setDraft.weightText == "225")
        #expect(viewModel.setDraft.repsText == "3")
    }

    @Test func saveEditAfterSetIsDeletedChangesNothing() throws {
        let storage = FailingWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)
        let setID = try logOneBenchSet(viewModel)
        viewModel.beginEdit(setID: setID)

        viewModel.deleteSet(id: setID)
        #expect(viewModel.editingSet == nil)
        let savesBefore = storage.saveCallCount
        viewModel.saveEdit()

        #expect(viewModel.editingSetID == nil)
        #expect(viewModel.activeWorkout?.totalSets == 0)
        #expect(storage.saveCallCount == savesBefore)
    }

    @Test func saveEditAfterExerciseIsDeletedChangesNothing() throws {
        let storage = FailingWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)
        let setID = try logOneBenchSet(viewModel)
        let exerciseID = try #require(viewModel.activeWorkout?.exercises[0].id)
        viewModel.beginEdit(setID: setID)

        viewModel.deleteExercise(id: exerciseID)
        #expect(viewModel.editingSet == nil)
        let savesBefore = storage.saveCallCount
        viewModel.saveEdit()

        #expect(viewModel.editingSetID == nil)
        #expect(viewModel.activeWorkout?.exercises.isEmpty == true)
        #expect(storage.saveCallCount == savesBefore)
    }

    @Test func saveEditAfterWorkoutIsDeletedChangesNothing() throws {
        let storage = FailingWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)
        let setID = try logOneBenchSet(viewModel)
        let workoutID = try #require(viewModel.activeWorkout?.id)
        viewModel.beginEdit(setID: setID)

        viewModel.deleteWorkout(id: workoutID)
        #expect(viewModel.editingSet == nil)
        let savesBefore = storage.saveCallCount
        viewModel.saveEdit()

        #expect(viewModel.editingSetID == nil)
        #expect(viewModel.workouts.isEmpty)
        #expect(storage.saveCallCount == savesBefore)
    }

    @Test func editDoesNotKeepForgottenWorkoutAlive() throws {
        let clock = TestClock(now: fixedDate)
        let viewModel = makeViewModel(storage: InMemoryWorkoutStorage(), now: { clock.now })
        let setID = try logOneBenchSet(viewModel)

        clock.now = fixedDate.addingTimeInterval(cutoff - 60)
        viewModel.beginEdit(setID: setID)
        viewModel.editDraft.repsText = "6"
        viewModel.saveEdit()
        clock.now = fixedDate.addingTimeInterval(cutoff + 1)
        viewModel.endForgottenWorkout()

        #expect(viewModel.activeWorkout == nil)
        #expect(viewModel.workouts.first?.endedAt == fixedDate)
        #expect(viewModel.workouts.first?.exercises[0].sets[0].reps == 6)
    }
}
