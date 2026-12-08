import Foundation
import Testing
import WorkoutCore
@testable import EpochLifts

/// Tests for deleting sets, exercises and workouts, and for exercise history.
@MainActor
struct WorkoutViewModelDeleteTests: WorkoutViewModelTestSupport {

    // MARK: - Deleting

    @Test func deleteLastSetOfPastWorkoutDeletesIt() throws {
        let past = pastWorkout(reps: [5])
        let storage = InMemoryWorkoutStorage(workouts: [past])
        let viewModel = makeViewModel(storage: storage)
        let setID = try #require(past.exercises[0].sets.first?.id)

        viewModel.deleteSet(id: setID)

        #expect(viewModel.workout(id: past.id) == nil)
        #expect(storage.loadWorkouts().isEmpty)
    }

    @Test func deleteLastExerciseOfPastWorkoutDeletesIt() {
        let past = pastWorkout(reps: [5, 4])
        let storage = InMemoryWorkoutStorage(workouts: [past])
        let viewModel = makeViewModel(storage: storage)

        viewModel.deleteExercise(id: past.exercises[0].id)

        #expect(viewModel.workout(id: past.id) == nil)
        #expect(storage.loadWorkouts().isEmpty)
    }

    @Test func deleteExerciseCancelsItsSetInProgress() throws {
        let counter = FakeRepCounter()
        let viewModel = makeViewModel(counter: counter)
        let exerciseID = try startWorkoutWithBench(viewModel)
        viewModel.beginSet(for: exerciseID)

        viewModel.deleteExercise(id: exerciseID)

        #expect(viewModel.activeWorkout?.exercises.isEmpty == true)
        #expect(viewModel.setPhase == .notStarted)
        #expect(counter.calls.last == .reset)
    }

    @Test func deleteWorkoutRemovesItAndSaves() throws {
        let storage = InMemoryWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)
        viewModel.startWorkout()
        let workoutID = try #require(viewModel.activeWorkout?.id)

        viewModel.deleteWorkout(id: workoutID)

        #expect(viewModel.workouts.isEmpty)
        #expect(storage.loadWorkouts().isEmpty)
    }

    @Test func deleteActiveWorkoutCancelsSetInProgress() throws {
        let viewModel = makeViewModel()
        let exerciseID = try startWorkoutWithBench(viewModel)
        viewModel.beginSet(for: exerciseID)
        let workoutID = try #require(viewModel.activeWorkout?.id)

        viewModel.deleteWorkout(id: workoutID)

        #expect(viewModel.setPhase == .notStarted)
    }

    @Test func changesSurviveReload() throws {
        let storage = InMemoryWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "225", reps: "5")

        let reloaded = makeViewModel(storage: storage)

        #expect(reloaded.workouts == viewModel.workouts)
        #expect(reloaded.activeWorkout?.totalSets == 1)
    }

    // MARK: - Exercise history

    @Test func editFromHistoryUpdatesRecords() throws {
        let past = pastWorkout(reps: [5, 8])
        let viewModel = makeViewModel(storage: InMemoryWorkoutStorage(workouts: [past]))
        let setID = past.exercises[0].sets[0].id

        viewModel.beginEdit(setID: setID)
        viewModel.editDraft.weightText = "200"
        viewModel.editDraft.repsText = "10"
        viewModel.saveEdit()

        let history = viewModel.exerciseHistory(forTypeID: bench.id)
        #expect(history.heaviestSet?.set.id == setID)
        #expect(history.mostRepsSet?.set.id == setID)
    }

    @Test func deletingOnlySetOfNewestWorkoutMovesLastTimeBack() throws {
        let older = Workout(
            startedAt: fixedDate.addingTimeInterval(-86_400),
            endedAt: fixedDate.addingTimeInterval(-82_800),
            exercises: [LoggedExercise(exercise: bench, sets: [benchSet(completedAt: fixedDate.addingTimeInterval(-86_000))])]
        )
        let newer = pastWorkout(reps: [5])
        let storage = InMemoryWorkoutStorage(workouts: [older, newer])
        let viewModel = makeViewModel(storage: storage)

        viewModel.deleteSet(id: newer.exercises[0].sets[0].id)

        let history = viewModel.exerciseHistory(forTypeID: bench.id)
        #expect(history.sessions.map(\.workoutID) == [older.id])
        #expect(history.lastSession?.workoutID == older.id)
        #expect(storage.loadWorkouts().map(\.id) == [older.id])
    }

    @Test func saveFailureDuringDeleteKeepsDeletionInMemory() throws {
        let storage = FailingWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)
        let setID = try logOneBenchSet(viewModel)

        storage.saveFails = true
        viewModel.deleteSet(id: setID)

        #expect(viewModel.exerciseHistory(forTypeID: bench.id).sessions.isEmpty)
        #expect(viewModel.storageErrorMessage != nil)
        #expect(storage.savedWorkouts?.first?.exercises[0].sets.count == 1)
    }
}
