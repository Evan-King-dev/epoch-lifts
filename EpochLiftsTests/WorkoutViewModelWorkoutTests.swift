import Foundation
import Testing
import WorkoutCore
@testable import EpochLifts

/// Tests for starting, ending and changing workouts.
@MainActor
struct WorkoutViewModelWorkoutTests: WorkoutViewModelTestSupport {

    // MARK: - Workouts

    @Test func startWorkoutCreatesActiveWorkoutAndSaves() throws {
        let storage = InMemoryWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)

        viewModel.startWorkout()

        let workout = try #require(viewModel.activeWorkout)
        #expect(workout.startedAt == fixedDate)
        #expect(storage.loadWorkouts() == viewModel.workouts)
    }

    @Test func startOrEndThatChangesNothingDoesNotSave() {
        let storage = FailingWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)

        viewModel.endWorkout()
        #expect(storage.saveCallCount == 0)

        viewModel.startWorkout()
        let savesAfterStart = storage.saveCallCount
        viewModel.startWorkout()
        #expect(storage.saveCallCount == savesAfterStart)
    }

    @Test func startWithExercisesSavesOnceWithAllOfThem() throws {
        let squat = ExerciseType(id: "squat-test", name: "Squat")
        let storage = FailingWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)

        viewModel.startWorkout(with: planned([squat, bench, squat]))

        let workout = try #require(viewModel.activeWorkout)
        #expect(workout.startedAt == fixedDate)
        #expect(workout.exercises.map(\.exercise) == [squat, bench, squat])
        #expect(storage.saveCallCount == 1)
        #expect(storage.savedWorkouts == [workout])
        #expect(viewModel.storageErrorMessage == nil)
    }

    /// Unlike `addExercise`, which opens the first set with a manual counter.
    @Test func startWithExercisesOpensNoSet() {
        let counter = FakeRepCounter(sourceType: .manual)
        let viewModel = makeViewModel(counter: counter)

        viewModel.startWorkout(with: planned([bench]))

        #expect(viewModel.setPhase == .notStarted)
        #expect(counter.calls.isEmpty)
    }

    @Test func startWithExercisesWhileActiveChangesNothingAndDoesNotSave() throws {
        let storage = FailingWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)
        let exerciseID = try startWorkoutWithBench(viewModel)
        let workoutsBefore = viewModel.workouts
        let savesBefore = storage.saveCallCount

        viewModel.startWorkout(with: planned([bench, bench]))

        #expect(viewModel.workouts == workoutsBefore)
        #expect(viewModel.setPhase == .enteringReps(exerciseID: exerciseID))
        #expect(storage.saveCallCount == savesBefore)
    }

    @Test func startWithNoExercisesStartsAnEmptyWorkout() throws {
        let storage = FailingWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)

        viewModel.startWorkout(with: [])

        #expect(try #require(viewModel.activeWorkout).exercises.isEmpty)
        #expect(storage.saveCallCount == 1)
    }

    /// The planned rest belongs to the exercise, not to the rest in progress (ADR-007).
    @Test func adjustingRestAndChangingTheGlobalDurationKeepPlannedRest() throws {
        let storage = FailingWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)
        viewModel.startWorkout(with: [PlannedExercise(exercise: bench, restDuration: 180)])
        let exerciseID = try #require(viewModel.activeWorkout?.exercises.first).id
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")

        viewModel.adjustRest(by: 15)
        viewModel.adjustRest(by: -15)
        viewModel.restDuration = 60
        viewModel.endWorkout()

        #expect(storage.savedWorkouts?.first?.exercises.map(\.restDuration) == [180])
    }

    /// The workout carries on in memory, and the next successful save writes all of it.
    @Test func saveFailureWhenStartingWithExercisesKeepsTheWorkout() throws {
        let storage = FailingWorkoutStorage(saveFails: true)
        let viewModel = makeViewModel(storage: storage)

        viewModel.startWorkout(with: planned([bench, bench]))

        #expect(storage.saveCallCount == 1)
        #expect(viewModel.storageErrorMessage != nil)
        let exercises = try #require(viewModel.activeWorkout).exercises
        #expect(exercises.count == 2)

        storage.saveFails = false
        logSet(viewModel, exerciseID: exercises[0].id, weight: "135", reps: "5")

        #expect(viewModel.storageErrorMessage == nil)
        #expect(storage.savedWorkouts == viewModel.workouts)
    }

    @Test func startWithExercisesAfterFailedLoadNeverSaves() {
        let storage = FailingWorkoutStorage(loadFails: true)
        let viewModel = makeViewModel(storage: storage)

        viewModel.startWorkout(with: planned([bench]))

        #expect(viewModel.activeWorkout?.exercises.count == 1)
        #expect(storage.saveCallCount == 0)
        #expect(viewModel.storageErrorMessage != nil)
    }

    @Test func canStartWorkoutOnlyWhenNoneIsActive() {
        let viewModel = makeViewModel()
        #expect(viewModel.canStartWorkout)

        viewModel.startWorkout()
        #expect(!viewModel.canStartWorkout)

        viewModel.endWorkout()
        #expect(viewModel.canStartWorkout)
    }

    @Test func endWorkoutSetsEndDateAndSaves() throws {
        let storage = InMemoryWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "8")

        viewModel.endWorkout()

        #expect(viewModel.activeWorkout == nil)
        #expect(viewModel.pastWorkouts.count == 1)
        let saved = try #require(storage.loadWorkouts().first)
        #expect(saved.endedAt == fixedDate)
        #expect(saved.totalSets == 1)
    }

    @Test func endWorkoutWithNoExercisesDeletesIt() {
        let storage = InMemoryWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)

        viewModel.startWorkout()
        viewModel.endWorkout()

        #expect(viewModel.workouts.isEmpty)
        #expect(storage.loadWorkouts().isEmpty)
        #expect(viewModel.canStartWorkout)
    }

    @Test func isSetInProgressFollowsSetFlow() throws {
        let viewModel = makeViewModel(counter: FakeRepCounter(sourceType: .watch))
        let exerciseID = try startWorkoutWithBench(viewModel)
        #expect(!viewModel.isSetInProgress)

        viewModel.beginSet(for: exerciseID)
        #expect(viewModel.isSetInProgress)

        viewModel.finishSet()
        #expect(viewModel.isSetInProgress)

        viewModel.cancelSet()
        #expect(!viewModel.isSetInProgress)
    }

    @Test func endWorkoutDiscardsUnfinishedSet() throws {
        let counter = FakeRepCounter()
        let viewModel = makeViewModel(counter: counter)
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "8")

        viewModel.beginSet(for: exerciseID)
        viewModel.endWorkout()

        #expect(viewModel.setPhase == .notStarted)
        #expect(viewModel.workouts[0].totalSets == 1)
        #expect(counter.calls.last == .reset)
    }

    @Test func addExerciseAppendsAndSaves() throws {
        let storage = InMemoryWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)

        _ = try startWorkoutWithBench(viewModel)

        #expect(viewModel.activeWorkout?.exercises.map(\.exercise) == [bench])
        #expect(storage.loadWorkouts() == viewModel.workouts)
    }

    @Test func addExerciseWithoutActiveWorkoutDoesNothing() {
        let viewModel = makeViewModel()
        viewModel.addExercise(bench)
        #expect(viewModel.workouts.isEmpty)
    }

    @Test func addExerciseOpensFirstSetForManualCounter() throws {
        let viewModel = makeViewModel()
        let exerciseID = try startWorkoutWithBench(viewModel)
        #expect(viewModel.setPhase == .enteringReps(exerciseID: exerciseID))
    }

    @Test func addExerciseDoesNotStartSensorCounting() throws {
        let counter = FakeRepCounter(sourceType: .watch)
        let viewModel = makeViewModel(counter: counter)
        _ = try startWorkoutWithBench(viewModel)

        #expect(viewModel.setPhase == .notStarted)
        #expect(counter.calls.isEmpty)
    }

    @Test func addExerciseKeepsSetInProgress() throws {
        let viewModel = makeViewModel()
        let benchID = try startWorkoutWithBench(viewModel)

        viewModel.addExercise(ExerciseType.defaults[1])

        #expect(viewModel.activeWorkout?.exercises.count == 2)
        #expect(viewModel.setPhase == .enteringReps(exerciseID: benchID))
    }
}
