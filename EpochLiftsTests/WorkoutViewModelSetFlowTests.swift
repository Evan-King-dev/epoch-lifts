import Foundation
import Testing
import WorkoutCore
@testable import EpochLifts

/// Tests for logging a set: the set flow, pre-fill and validation.
@MainActor
struct WorkoutViewModelSetFlowTests: WorkoutViewModelTestSupport {

    // MARK: - Set flow

    @Test func manualBeginSetGoesStraightToEnteringReps() throws {
        let counter = FakeRepCounter()
        let viewModel = makeViewModel(counter: counter)
        let exerciseID = try startWorkoutWithBench(viewModel)
        viewModel.cancelSet()

        viewModel.beginSet(for: exerciseID)

        #expect(Array(counter.calls.suffix(3)) == [.reset, .startCounting, .stopCounting])
        #expect(viewModel.setPhase == .enteringReps(exerciseID: exerciseID))
    }

    @Test func sensorBeginSetResetsAndStartsCounter() throws {
        let counter = FakeRepCounter(sourceType: .watch)
        let viewModel = makeViewModel(counter: counter)
        let exerciseID = try startWorkoutWithBench(viewModel)

        viewModel.beginSet(for: exerciseID)

        #expect(counter.calls == [.reset, .startCounting])
        #expect(viewModel.setPhase == .lifting(exerciseID: exerciseID))
    }

    @Test func beginSetForUnknownExerciseDoesNothing() {
        let counter = FakeRepCounter()
        let viewModel = makeViewModel(counter: counter)
        viewModel.startWorkout()

        viewModel.beginSet(for: UUID())

        #expect(viewModel.setPhase == .notStarted)
        #expect(counter.calls.isEmpty)
    }

    @Test func sensorFinishSetStopsCounter() throws {
        let counter = FakeRepCounter(sourceType: .watch)
        let viewModel = makeViewModel(counter: counter)
        let exerciseID = try startWorkoutWithBench(viewModel)

        viewModel.beginSet(for: exerciseID)
        viewModel.finishSet()

        #expect(counter.calls.last == .stopCounting)
        #expect(viewModel.setPhase == .enteringReps(exerciseID: exerciseID))
    }

    @Test func completeSetSavesSetFromCounter() throws {
        let storage = InMemoryWorkoutStorage()
        let counter = FakeRepCounter()
        let viewModel = makeViewModel(storage: storage, counter: counter)
        let exerciseID = try startWorkoutWithBench(viewModel)

        logSet(viewModel, exerciseID: exerciseID, weight: "225", reps: "5")

        let set = try #require(viewModel.activeWorkout?.exercises[0].sets.first)
        #expect(set.reps == 5)
        #expect(set.weightLb == 225)
        #expect(set.completedAt == fixedDate)
        #expect(set.repSource == .manual)
        #expect(counter.calls.contains(.correctCount(5)))
        #expect(storage.loadWorkouts() == viewModel.workouts)
    }

    @Test func completeSetClearsInputAndResetsCounter() throws {
        let counter = FakeRepCounter()
        let viewModel = makeViewModel(counter: counter)
        let exerciseID = try startWorkoutWithBench(viewModel)

        logSet(viewModel, exerciseID: exerciseID, weight: "225", reps: "5")

        #expect(viewModel.setPhase == .notStarted)
        #expect(viewModel.setDraft.weightText.isEmpty)
        #expect(viewModel.setDraft.repsText.isEmpty)
        #expect(counter.count == 0)
    }

    @Test func sensorCountFillsRepsBox() throws {
        let counter = FakeRepCounter(sourceType: .watch)
        let viewModel = makeViewModel(counter: counter)
        let exerciseID = try startWorkoutWithBench(viewModel)

        viewModel.beginSet(for: exerciseID)
        counter.count = 8
        viewModel.finishSet()
        #expect(viewModel.setDraft.repsText == "8")

        viewModel.setDraft.weightText = "135"
        viewModel.completeSet()

        let set = try #require(viewModel.activeWorkout?.exercises[0].sets.first)
        #expect(set.reps == 8)
        #expect(set.repSource == .watch)
    }

    @Test func typedRepsOverrideSensorCount() throws {
        let counter = FakeRepCounter(sourceType: .watch)
        let viewModel = makeViewModel(counter: counter)
        let exerciseID = try startWorkoutWithBench(viewModel)

        viewModel.beginSet(for: exerciseID)
        counter.count = 8
        viewModel.finishSet()
        viewModel.setDraft.weightText = "135"
        viewModel.setDraft.repsText = "7"
        viewModel.completeSet()

        #expect(viewModel.activeWorkout?.exercises[0].sets.first?.reps == 7)
    }

    @Test func cancelSetSavesNothing() throws {
        let counter = FakeRepCounter(sourceType: .watch)
        let viewModel = makeViewModel(counter: counter)
        let exerciseID = try startWorkoutWithBench(viewModel)

        viewModel.beginSet(for: exerciseID)
        viewModel.cancelSet()

        #expect(viewModel.setPhase == .notStarted)
        #expect(viewModel.workouts[0].totalSets == 0)
        #expect(counter.calls == [.reset, .startCounting, .stopCounting, .reset])
    }

    // MARK: - Pre-fill

    @Test func firstSetWithNoHistoryStartsWithEmptyBoxes() throws {
        let viewModel = makeViewModel()
        _ = try startWorkoutWithBench(viewModel)

        #expect(viewModel.setDraft.weightText.isEmpty)
        #expect(viewModel.setDraft.repsText.isEmpty)
    }

    @Test func firstSetPrefillsWeightAndRepsFromPastWorkout() throws {
        let pastSet = benchSet(reps: 5, completedAt: fixedDate.addingTimeInterval(-86_400))
        let past = Workout(
            startedAt: pastSet.completedAt,
            endedAt: pastSet.completedAt,
            exercises: [LoggedExercise(exercise: bench, sets: [pastSet])]
        )
        let viewModel = makeViewModel(storage: InMemoryWorkoutStorage(workouts: [past]))

        _ = try startWorkoutWithBench(viewModel)

        #expect(viewModel.setDraft.weightText == "135")
        #expect(viewModel.setDraft.repsText == "5")
    }

    @Test func nextSetPrefillsPreviousWeightAndReps() throws {
        let viewModel = makeViewModel()
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "225", reps: "5")

        viewModel.beginSet(for: exerciseID)

        #expect(viewModel.setDraft.weightText == "225")
        #expect(viewModel.setDraft.repsText == "5")
    }

    @Test func sensorCountWinsOverPreviousReps() throws {
        let counter = FakeRepCounter(sourceType: .watch)
        let viewModel = makeViewModel(counter: counter)
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "225", reps: "5")

        viewModel.beginSet(for: exerciseID)
        counter.count = 3
        viewModel.finishSet()

        #expect(viewModel.setDraft.repsText == "3")
    }

    @Test func secondCopyOfExercisePrefillsFromFirstCopy() throws {
        let viewModel = makeViewModel()
        let firstCopyID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: firstCopyID, weight: "225", reps: "5")

        viewModel.addExercise(bench)

        #expect(viewModel.setDraft.weightText == "225")
        #expect(viewModel.setDraft.repsText == "5")
    }

    // MARK: - Validation

    @Test(arguments: ["", "abc", "-5", "nan"])
    func invalidWeightIsRejected(weight: String) throws {
        let viewModel = makeViewModel()
        let exerciseID = try startWorkoutWithBench(viewModel)

        logSet(viewModel, exerciseID: exerciseID, weight: weight, reps: "5")

        #expect(viewModel.setDraft.errorMessage != nil)
        #expect(viewModel.setPhase == .enteringReps(exerciseID: exerciseID))
        #expect(viewModel.workouts[0].totalSets == 0)
    }

    @Test(arguments: ["", "0", "-1", "2.5", "x"])
    func invalidRepsAreRejected(reps: String) throws {
        let viewModel = makeViewModel()
        let exerciseID = try startWorkoutWithBench(viewModel)

        logSet(viewModel, exerciseID: exerciseID, weight: "225", reps: reps)

        #expect(viewModel.setDraft.errorMessage != nil)
        #expect(viewModel.setPhase == .enteringReps(exerciseID: exerciseID))
        #expect(viewModel.workouts[0].totalSets == 0)
    }

    @Test func bodyweightSetIsAccepted() throws {
        let viewModel = makeViewModel()
        let exerciseID = try startWorkoutWithBench(viewModel)

        logSet(viewModel, exerciseID: exerciseID, weight: "0", reps: "10")

        #expect(viewModel.activeWorkout?.exercises[0].sets.first?.weightLb == 0)
    }
}
