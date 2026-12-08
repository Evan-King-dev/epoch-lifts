import Foundation
import Testing
import WorkoutCore
@testable import EpochLifts

/// Tests for loading saved workouts and ending forgotten ones.
@MainActor
struct WorkoutViewModelLoadingTests: WorkoutViewModelTestSupport {

    // MARK: - Loading

    @Test func startsEmptyWithNoSavedWorkouts() {
        let viewModel = makeViewModel()
        #expect(viewModel.workouts.isEmpty)
        #expect(viewModel.activeWorkout == nil)
        #expect(viewModel.setPhase == .notStarted)
        #expect(viewModel.storageErrorMessage == nil)
    }

    @Test func resumesActiveWorkoutAfterReload() {
        let unfinished = Workout(startedAt: fixedDate)
        let viewModel = makeViewModel(storage: InMemoryWorkoutStorage(workouts: [unfinished]))
        #expect(viewModel.activeWorkout?.id == unfinished.id)
    }

    @Test func loadFailureShowsErrorAndNeverSaves() {
        let storage = FailingWorkoutStorage(loadFails: true)
        let viewModel = makeViewModel(storage: storage)
        #expect(storage.saveCallCount == 0)

        viewModel.startWorkout()
        viewModel.addExercise(bench)
        viewModel.endWorkout()

        #expect(viewModel.storageErrorMessage != nil)
        #expect(storage.saveCallCount == 0)
    }

    @Test func saveFailureShowsError() {
        let storage = FailingWorkoutStorage(saveFails: true)
        let viewModel = makeViewModel(storage: storage)

        viewModel.startWorkout()

        #expect(storage.saveCallCount == 1)
        #expect(viewModel.storageErrorMessage != nil)
    }

    @Test func successfulSaveClearsEarlierSaveError() {
        let storage = FailingWorkoutStorage(saveFails: true)
        let viewModel = makeViewModel(storage: storage)
        viewModel.startWorkout()
        #expect(viewModel.storageErrorMessage != nil)

        storage.saveFails = false
        viewModel.addExercise(bench)

        #expect(viewModel.storageErrorMessage == nil)
    }

    @Test func saveFailureDuringCompleteSetKeepsSetInMemory() throws {
        let storage = FailingWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)
        let exerciseID = try startWorkoutWithBench(viewModel)

        storage.saveFails = true
        logSet(viewModel, exerciseID: exerciseID, weight: "225", reps: "5")

        #expect(viewModel.activeWorkout?.exercises[0].sets.count == 1)
        #expect(viewModel.storageErrorMessage != nil)
        #expect(viewModel.setPhase == .notStarted)
    }

    // MARK: - Forgotten workouts

    /// An active workout that started 6 hours before `fixedDate`, with one bench press set per date given.
    func makeActiveWorkout(setsCompletedAt dates: [Date]) -> Workout {
        Workout(
            startedAt: fixedDate.addingTimeInterval(-6 * 60 * 60),
            exercises: [LoggedExercise(exercise: bench, sets: dates.map { benchSet(completedAt: $0) })]
        )
    }

    @Test func workoutWithLastSetJustOverCutoffEndsAtLastSetAndSaves() {
        let lastSetDate = fixedDate.addingTimeInterval(-cutoff - 1)
        let workout = makeActiveWorkout(setsCompletedAt: [lastSetDate.addingTimeInterval(-600), lastSetDate])
        let storage = InMemoryWorkoutStorage(workouts: [workout])
        let viewModel = makeViewModel(storage: storage)

        #expect(viewModel.activeWorkout == nil)
        #expect(viewModel.workouts.first?.endedAt == lastSetDate)
        #expect(storage.loadWorkouts() == viewModel.workouts)
    }

    @Test func workoutThatBecomesForgottenAfterLoadEndsWhenCheckedAgain() throws {
        let clock = TestClock(now: fixedDate)
        let storage = InMemoryWorkoutStorage()
        let viewModel = makeViewModel(storage: storage, now: { clock.now })
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")

        clock.now = fixedDate.addingTimeInterval(cutoff - 1)
        viewModel.endForgottenWorkout()
        #expect(viewModel.activeWorkout != nil)

        clock.now = fixedDate.addingTimeInterval(cutoff + 1)
        viewModel.endForgottenWorkout()
        #expect(viewModel.activeWorkout == nil)
        #expect(viewModel.workouts.first?.endedAt == fixedDate)
        #expect(storage.loadWorkouts() == viewModel.workouts)
    }

    @Test func endingForgottenWorkoutDiscardsUnfinishedSet() throws {
        let clock = TestClock(now: fixedDate)
        let viewModel = makeViewModel(storage: InMemoryWorkoutStorage(), now: { clock.now })
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")
        viewModel.beginSet(for: exerciseID)

        clock.now = fixedDate.addingTimeInterval(cutoff + 1)
        viewModel.endForgottenWorkout()

        #expect(viewModel.setPhase == .notStarted)
        #expect(viewModel.workouts.first?.totalSets == 1)
    }

    @Test func endingForgottenWorkoutLeavesEndedWorkoutsUnchanged() {
        let oldSet = fixedDate.addingTimeInterval(-3 * 24 * 60 * 60)
        let ended = Workout(
            startedAt: oldSet.addingTimeInterval(-600),
            endedAt: oldSet.addingTimeInterval(600),
            exercises: [LoggedExercise(exercise: bench, sets: [benchSet(completedAt: oldSet)])]
        )
        let lastSetDate = fixedDate.addingTimeInterval(-cutoff - 1)
        let forgotten = makeActiveWorkout(setsCompletedAt: [lastSetDate])
        let viewModel = makeViewModel(storage: InMemoryWorkoutStorage(workouts: [ended, forgotten]))

        #expect(viewModel.workouts.count == 2)
        #expect(viewModel.workouts.first == ended)
        #expect(viewModel.workouts.last?.endedAt == lastSetDate)
    }

    @Test func forgottenCheckOnRecentWorkoutDoesNotSave() {
        let storage = FailingWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)
        viewModel.startWorkout()
        let savesBefore = storage.saveCallCount

        viewModel.endForgottenWorkout()

        #expect(viewModel.activeWorkout != nil)
        #expect(storage.saveCallCount == savesBefore)
    }
}
