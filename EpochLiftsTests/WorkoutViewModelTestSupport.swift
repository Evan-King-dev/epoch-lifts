import Foundation
import Testing
import WorkoutCore
@testable import EpochLifts

/// Shared fixtures and steps for the `WorkoutViewModel` test suites, provided as a protocol extension.
@MainActor
protocol WorkoutViewModelTestSupport {}

extension WorkoutViewModelTestSupport {

    var fixedDate: Date { Date(timeIntervalSince1970: 1_800_000_000) }
    var bench: ExerciseType { ExerciseType.defaults[0] }

    /// How long after its last set an active workout counts as forgotten.
    var cutoff: TimeInterval { WorkoutHistory.forgottenWorkoutCutoff }

    /// - Parameter now: The current time. Defaults to `fixedDate`; pass a `TestClock` to move it.
    func makeViewModel(
        storage: any WorkoutStorage = InMemoryWorkoutStorage(),
        counter: FakeRepCounter = FakeRepCounter(),
        restAlert: FakeRestAlert = FakeRestAlert(),
        settings: UserDefaults = makeTestSettings(),
        now: (() -> Date)? = nil
    ) -> WorkoutViewModel {
        let date = fixedDate
        return WorkoutViewModel(
            storage: storage,
            repCounter: counter,
            restAlert: restAlert,
            settings: settings,
            now: now ?? { date }
        )
    }

    /// Starts a workout, adds bench press, and returns the new exercise's ID.
    func startWorkoutWithBench(_ viewModel: WorkoutViewModel) throws -> UUID {
        viewModel.startWorkout()
        viewModel.addExercise(bench)
        return try #require(viewModel.activeWorkout?.exercises.last?.id)
    }

    /// A bench press set of 135 lb completed at `completedAt`.
    func benchSet(reps: Int = 5, completedAt: Date) -> LoggedSet {
        LoggedSet(reps: reps, weightLb: 135, completedAt: completedAt, repSource: .manual)
    }

    /// Logs one full set through the normal flow. Works with manual and sensor counters:
    /// steps that don't apply to the current phase do nothing.
    func logSet(_ viewModel: WorkoutViewModel, exerciseID: UUID, weight: String, reps: String) {
        viewModel.beginSet(for: exerciseID)
        viewModel.finishSet()
        viewModel.setDraft.weightText = weight
        viewModel.setDraft.repsText = reps
        viewModel.completeSet()
    }

    /// Starts a workout with one bench press set of 135 lb × 5 and returns that set's ID.
    func logOneBenchSet(_ viewModel: WorkoutViewModel) throws -> UUID {
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")
        return try #require(viewModel.activeWorkout?.exercises[0].sets.last?.id)
    }

    /// An ended workout with one bench press exercise holding the given rep counts as sets.
    func pastWorkout(reps: [Int]) -> Workout {
        let sets = reps.map { benchSet(reps: $0, completedAt: fixedDate) }
        return Workout(
            startedAt: fixedDate,
            endedAt: fixedDate.addingTimeInterval(3600),
            exercises: [LoggedExercise(exercise: bench, sets: sets)]
        )
    }
}
