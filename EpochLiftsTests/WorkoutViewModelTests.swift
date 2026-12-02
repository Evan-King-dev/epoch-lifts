import Foundation
import Testing
import WorkoutCore
@testable import EpochLifts

@MainActor
struct WorkoutViewModelTests {

    let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)
    let bench = ExerciseType.defaults[0]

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

    var cutoff: TimeInterval { WorkoutViewModel.forgottenWorkoutCutoff }

    @Test func workoutWithLastSetJustUnderCutoffStaysActive() {
        let workout = makeActiveWorkout(setsCompletedAt: [fixedDate.addingTimeInterval(-cutoff + 1)])
        let viewModel = makeViewModel(storage: InMemoryWorkoutStorage(workouts: [workout]))

        #expect(viewModel.activeWorkout == workout)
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

    @Test func workoutWithNoSetsStartedJustUnderCutoffStaysActive() {
        let workout = Workout(startedAt: fixedDate.addingTimeInterval(-cutoff + 1))
        let viewModel = makeViewModel(storage: InMemoryWorkoutStorage(workouts: [workout]))

        #expect(viewModel.activeWorkout == workout)
    }

    @Test func forgottenWorkoutWithNoSetsIsDeletedAndSaved() {
        let workout = Workout(startedAt: fixedDate.addingTimeInterval(-cutoff - 1))
        let storage = InMemoryWorkoutStorage(workouts: [workout])
        let viewModel = makeViewModel(storage: storage)

        #expect(viewModel.workouts.isEmpty)
        #expect(storage.loadWorkouts().isEmpty)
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

    // MARK: - Workouts

    @Test func startWorkoutCreatesActiveWorkoutAndSaves() throws {
        let storage = InMemoryWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)

        viewModel.startWorkout()

        let workout = try #require(viewModel.activeWorkout)
        #expect(workout.startedAt == fixedDate)
        #expect(storage.loadWorkouts() == viewModel.workouts)
    }

    @Test func startWorkoutTwiceDoesNothing() {
        let viewModel = makeViewModel()
        viewModel.startWorkout()
        viewModel.startWorkout()
        #expect(viewModel.workouts.count == 1)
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

    /// Covers duplicates with different rests, nil, and an out-of-range value.
    @Test func startWithExercisesSavesEachRestUnchanged() {
        let storage = FailingWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)

        viewModel.startWorkout(with: [
            PlannedExercise(exercise: bench, restDuration: 180),
            PlannedExercise(exercise: bench, restDuration: nil),
            PlannedExercise(exercise: bench, restDuration: -5),
        ])

        #expect(storage.savedWorkouts?.first?.exercises.map(\.restDuration) == [180, nil, -5])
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

    @Test func pastWorkoutsAreEndedOnesNewestFirst() {
        let older = Workout(startedAt: fixedDate, endedAt: fixedDate.addingTimeInterval(3600))
        let newer = Workout(
            startedAt: fixedDate.addingTimeInterval(86_400),
            endedAt: fixedDate.addingTimeInterval(90_000)
        )
        let active = Workout(startedAt: fixedDate.addingTimeInterval(172_800))
        let storage = InMemoryWorkoutStorage(workouts: [older, newer, active])

        let viewModel = makeViewModel(storage: storage)

        #expect(viewModel.pastWorkouts.map(\.id) == [newer.id, older.id])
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

    @Test func endWorkoutWithExercisesButNoSetsDeletesIt() throws {
        let storage = InMemoryWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)
        _ = try startWorkoutWithBench(viewModel)

        viewModel.endWorkout()

        #expect(viewModel.workouts.isEmpty)
        #expect(storage.loadWorkouts().isEmpty)
    }

    @Test func isActiveWorkoutEmptyUntilFirstSet() throws {
        let viewModel = makeViewModel()
        #expect(!viewModel.isActiveWorkoutEmpty)

        let exerciseID = try startWorkoutWithBench(viewModel)
        #expect(viewModel.isActiveWorkoutEmpty)

        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "8")
        #expect(!viewModel.isActiveWorkoutEmpty)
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

    @Test func latestSetByCompletedAtWinsOverLatestCopy() throws {
        let earlier = fixedDate.addingTimeInterval(-600)
        let later = fixedDate.addingTimeInterval(-60)
        let firstCopy = LoggedExercise(exercise: bench, sets: [
            LoggedSet(reps: 3, weightLb: 225, completedAt: later, repSource: .manual),
        ])
        let secondCopy = LoggedExercise(exercise: bench, sets: [
            LoggedSet(reps: 8, weightLb: 185, completedAt: earlier, repSource: .manual),
        ])
        let workout = Workout(startedAt: earlier, exercises: [firstCopy, secondCopy])
        let viewModel = makeViewModel(storage: InMemoryWorkoutStorage(workouts: [workout]))

        viewModel.beginSet(for: secondCopy.id)

        #expect(viewModel.setDraft.weightText == "225")
        #expect(viewModel.setDraft.repsText == "3")
    }

    @Test func copyMatchesByExerciseTypeIDNotName() throws {
        let renamedBench = ExerciseType(id: bench.id, name: "Flat Bench")
        let viewModel = makeViewModel()
        let firstCopyID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: firstCopyID, weight: "225", reps: "5")

        viewModel.addExercise(renamedBench)

        #expect(viewModel.setDraft.weightText == "225")
        #expect(viewModel.setDraft.repsText == "5")
    }

    @Test func differentExerciseTypeIsNeverUsedForPrefill() throws {
        let squat = try #require(ExerciseType.defaults.first { $0.id == "back-squat" })
        let viewModel = makeViewModel()
        let benchID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: benchID, weight: "225", reps: "5")

        viewModel.addExercise(squat)

        #expect(viewModel.setDraft.weightText.isEmpty)
        #expect(viewModel.setDraft.repsText.isEmpty)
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

    // MARK: - Editing saved sets

    /// Starts a workout with one bench press set of 135 lb × 5 and returns that set's ID.
    func logOneBenchSet(_ viewModel: WorkoutViewModel) throws -> UUID {
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")
        return try #require(viewModel.activeWorkout?.exercises[0].sets.last?.id)
    }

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

    // MARK: - Deleting

    @Test func deleteSetRemovesOnlyThatSet() throws {
        let viewModel = makeViewModel()
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "225", reps: "5")
        logSet(viewModel, exerciseID: exerciseID, weight: "225", reps: "4")
        let firstSetID = try #require(viewModel.activeWorkout?.exercises[0].sets.first?.id)

        viewModel.deleteSet(id: firstSetID)

        #expect(viewModel.activeWorkout?.exercises[0].sets.map(\.reps) == [4])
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

    @Test func deleteLastSetOfPastWorkoutDeletesIt() throws {
        let past = pastWorkout(reps: [5])
        let storage = InMemoryWorkoutStorage(workouts: [past])
        let viewModel = makeViewModel(storage: storage)
        let setID = try #require(past.exercises[0].sets.first?.id)

        viewModel.deleteSet(id: setID)

        #expect(viewModel.workout(id: past.id) == nil)
        #expect(storage.loadWorkouts().isEmpty)
    }

    @Test func deleteSetKeepsPastWorkoutWithOtherSets() throws {
        let past = pastWorkout(reps: [5, 4])
        let viewModel = makeViewModel(storage: InMemoryWorkoutStorage(workouts: [past]))
        let setID = try #require(past.exercises[0].sets.first?.id)

        viewModel.deleteSet(id: setID)

        #expect(viewModel.workout(id: past.id)?.totalSets == 1)
    }

    @Test func deleteLastExerciseOfPastWorkoutDeletesIt() {
        let past = pastWorkout(reps: [5, 4])
        let storage = InMemoryWorkoutStorage(workouts: [past])
        let viewModel = makeViewModel(storage: storage)

        viewModel.deleteExercise(id: past.exercises[0].id)

        #expect(viewModel.workout(id: past.id) == nil)
        #expect(storage.loadWorkouts().isEmpty)
    }

    @Test func deleteLastSetOfActiveWorkoutKeepsIt() throws {
        let viewModel = makeViewModel()
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")
        let setID = try #require(viewModel.activeWorkout?.exercises[0].sets.first?.id)

        viewModel.deleteSet(id: setID)

        #expect(viewModel.activeWorkout?.totalSets == 0)
    }

    @Test func workoutLookupFindsByID() {
        let past = pastWorkout(reps: [5])
        let viewModel = makeViewModel(storage: InMemoryWorkoutStorage(workouts: [past]))

        #expect(viewModel.workout(id: past.id) == past)
        #expect(viewModel.workout(id: UUID()) == nil)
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

    // MARK: - Rest timer

    @Test func restDurationDefaultsToTwoMinutes() {
        #expect(makeViewModel().restDuration == RestTimer.defaultDuration)
    }

    @Test func savingSetStartsRestAndSchedulesAlert() throws {
        let alert = FakeRestAlert()
        let viewModel = makeViewModel(restAlert: alert)
        let exerciseID = try startWorkoutWithBench(viewModel)

        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")

        let endsAt = fixedDate.addingTimeInterval(RestTimer.defaultDuration)
        #expect(viewModel.restTimer.endsAt == endsAt)
        #expect(alert.calls == [.schedule(endsAt)])
    }

    @Test func restStartsWhenSetIsCompleted() throws {
        let clock = TestClock(now: fixedDate)
        let viewModel = makeViewModel(now: {
            defer { clock.now = clock.now.addingTimeInterval(1) }
            return clock.now
        })
        let exerciseID = try startWorkoutWithBench(viewModel)

        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")

        let completedAt = try #require(viewModel.activeWorkout?.exercises.last?.sets.last?.completedAt)
        #expect(viewModel.restTimer.endsAt == completedAt.addingTimeInterval(RestTimer.defaultDuration))
    }

    @Test func invalidSetDoesNotStartRest() throws {
        let alert = FakeRestAlert()
        let viewModel = makeViewModel(restAlert: alert)
        let exerciseID = try startWorkoutWithBench(viewModel)

        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "0")

        #expect(viewModel.restTimer.endsAt == nil)
        #expect(alert.calls.isEmpty)
    }

    @Test func restUsesChosenDuration() throws {
        let viewModel = makeViewModel()
        let exerciseID = try startWorkoutWithBench(viewModel)
        viewModel.restDuration = 90

        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")

        #expect(viewModel.restTimer.endsAt == fixedDate.addingTimeInterval(90))
    }

    @Test func chosenDurationIsKeptAfterReload() {
        let settings = makeTestSettings()
        makeViewModel(settings: settings).restDuration = 180

        #expect(makeViewModel(settings: settings).restDuration == 180)
    }

    @Test func savedDurationOutOfRangeIsClamped() {
        let settings = makeTestSettings()
        settings.set(5000.0, forKey: WorkoutViewModel.restDurationKey)

        #expect(makeViewModel(settings: settings).restDuration == RestTimer.durationRange.upperBound)
    }

    @Test func changingDurationKeepsRunningRest() throws {
        let alert = FakeRestAlert()
        let viewModel = makeViewModel(restAlert: alert)
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")

        viewModel.restDuration = 60

        #expect(viewModel.restTimer.endsAt == fixedDate.addingTimeInterval(RestTimer.defaultDuration))
        #expect(alert.calls.count == 1)
    }

    @Test func nextSavedSetRestartsRest() throws {
        let clock = TestClock(now: fixedDate)
        let alert = FakeRestAlert()
        let viewModel = makeViewModel(restAlert: alert, now: { clock.now })
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")

        clock.now = fixedDate.addingTimeInterval(150)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")

        let secondEnd = clock.now.addingTimeInterval(RestTimer.defaultDuration)
        #expect(viewModel.restTimer.endsAt == secondEnd)
        #expect(alert.calls.last == .schedule(secondEnd))
    }

    @Test func openingNextSetKeepsRest() throws {
        let alert = FakeRestAlert()
        let viewModel = makeViewModel(restAlert: alert)
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")

        viewModel.beginSet(for: exerciseID)
        viewModel.cancelSet()

        #expect(viewModel.restTimer.endsAt != nil)
        #expect(alert.calls.count == 1)
    }

    @Test func skipRestStopsRestAndCancelsAlert() throws {
        let alert = FakeRestAlert()
        let viewModel = makeViewModel(restAlert: alert)
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")

        viewModel.skipRest()

        #expect(viewModel.restTimer.endsAt == nil)
        #expect(alert.calls.last == .cancel)
    }

    @Test func skipRestWithNoRestDoesNothing() {
        let alert = FakeRestAlert()
        let viewModel = makeViewModel(restAlert: alert)

        viewModel.skipRest()

        #expect(alert.calls.isEmpty)
    }

    @Test(arguments: [15.0, -15.0])
    func adjustRestReschedulesAlert(seconds: TimeInterval) throws {
        let clock = TestClock(now: fixedDate)
        let alert = FakeRestAlert()
        let viewModel = makeViewModel(restAlert: alert, now: { clock.now })
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")

        clock.now = fixedDate.addingTimeInterval(30)
        viewModel.adjustRest(by: seconds)

        let firstEnd = fixedDate.addingTimeInterval(RestTimer.defaultDuration)
        let newEnd = firstEnd.addingTimeInterval(seconds)
        #expect(viewModel.restTimer.endsAt == newEnd)
        #expect(alert.calls == [.schedule(firstEnd), .schedule(newEnd)])
        #expect(viewModel.restDuration == RestTimer.defaultDuration)
    }

    @Test func adjustRestToZeroCancelsAlert() throws {
        let clock = TestClock(now: fixedDate)
        let alert = FakeRestAlert()
        let viewModel = makeViewModel(restAlert: alert, now: { clock.now })
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")

        clock.now = fixedDate.addingTimeInterval(RestTimer.defaultDuration - 10)
        viewModel.adjustRest(by: -15)

        let firstEnd = fixedDate.addingTimeInterval(RestTimer.defaultDuration)
        #expect(viewModel.restTimer.isFinished(now: clock.now))
        #expect(alert.calls == [.schedule(firstEnd), .cancel])
    }

    @Test func adjustRestWithNoRestDoesNothing() {
        let alert = FakeRestAlert()
        let viewModel = makeViewModel(restAlert: alert)

        viewModel.adjustRest(by: 15)

        #expect(viewModel.restTimer.endsAt == nil)
        #expect(alert.calls.isEmpty)
    }

    @Test func adjustRestAfterRestIsOverDoesNothing() throws {
        let clock = TestClock(now: fixedDate)
        let alert = FakeRestAlert()
        let viewModel = makeViewModel(restAlert: alert, now: { clock.now })
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")

        let endsAt = fixedDate.addingTimeInterval(RestTimer.defaultDuration)
        clock.now = endsAt
        viewModel.adjustRest(by: 15)

        #expect(viewModel.restTimer.endsAt == endsAt)
        #expect(alert.calls == [.schedule(endsAt)])
    }

    @Test func endingWorkoutStopsRest() throws {
        let alert = FakeRestAlert()
        let viewModel = makeViewModel(restAlert: alert)
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")

        viewModel.endWorkout()

        #expect(viewModel.restTimer.endsAt == nil)
        #expect(alert.calls.last == .cancel)
    }

    @Test func endingForgottenWorkoutStopsRest() throws {
        let clock = TestClock(now: fixedDate)
        let alert = FakeRestAlert()
        let viewModel = makeViewModel(restAlert: alert, now: { clock.now })
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")

        clock.now = fixedDate.addingTimeInterval(cutoff + 1)
        viewModel.endForgottenWorkout()

        #expect(viewModel.restTimer.endsAt == nil)
        #expect(alert.calls.last == .cancel)
    }

    @Test func deletingActiveWorkoutStopsRest() throws {
        let alert = FakeRestAlert()
        let viewModel = makeViewModel(restAlert: alert)
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")
        let workoutID = try #require(viewModel.activeWorkout?.id)

        viewModel.deleteWorkout(id: workoutID)

        #expect(viewModel.restTimer.endsAt == nil)
        #expect(alert.calls.last == .cancel)
    }

    @Test func deletingSavedSetKeepsRest() throws {
        let alert = FakeRestAlert()
        let viewModel = makeViewModel(restAlert: alert)
        let exerciseID = try startWorkoutWithBench(viewModel)
        logSet(viewModel, exerciseID: exerciseID, weight: "135", reps: "5")
        let setID = try #require(viewModel.activeWorkout?.exercises.first?.sets.first?.id)

        viewModel.deleteSet(id: setID)

        #expect(viewModel.restTimer.endsAt != nil)
        #expect(alert.calls.count == 1)
    }

    // MARK: - Per-exercise rest (ADR-018)

    /// Starts a workout with one bench press per rest given, and returns their IDs in order.
    func startWorkout(_ viewModel: WorkoutViewModel, rests: [TimeInterval?]) throws -> [UUID] {
        viewModel.startWorkout(with: rests.map { PlannedExercise(exercise: bench, restDuration: $0) })
        return try #require(viewModel.activeWorkout).exercises.map(\.id)
    }

    @Test(arguments: [(180.0, 180.0), (15, 15), (600, 600), (-5, 15), (0, 15), (5000, 600)])
    func restUsesTheExercisesOwnValueClamped(stored: TimeInterval, expected: TimeInterval) throws {
        let alert = FakeRestAlert()
        let storage = InMemoryWorkoutStorage()
        let viewModel = makeViewModel(storage: storage, restAlert: alert)
        let ids = try startWorkout(viewModel, rests: [stored])

        logSet(viewModel, exerciseID: ids[0], weight: "135", reps: "5")

        let endsAt = fixedDate.addingTimeInterval(expected)
        #expect(viewModel.restTimer.endsAt == endsAt)
        #expect(alert.calls == [.schedule(endsAt)])
        #expect(storage.loadWorkouts()[0].exercises[0].restDuration == stored)
    }

    @Test func restUsesTheGlobalDurationWhenTheExerciseHasNone() throws {
        let storage = InMemoryWorkoutStorage()
        let viewModel = makeViewModel(storage: storage)
        viewModel.restDuration = 90
        let ids = try startWorkout(viewModel, rests: [nil])

        logSet(viewModel, exerciseID: ids[0], weight: "135", reps: "5")

        #expect(viewModel.restTimer.endsAt == fixedDate.addingTimeInterval(90))
        let saved = try #require(storage.loadWorkouts().first?.exercises.first)
        #expect(saved.sets.count == 1)
        #expect(saved.restDuration == nil)
    }

    @Test func copiesOfAnExerciseUseTheirOwnRests() throws {
        let viewModel = makeViewModel()
        let ids = try startWorkout(viewModel, rests: [180, nil, 60])

        for (id, expected) in zip(ids, [180, RestTimer.defaultDuration, 60]) {
            logSet(viewModel, exerciseID: id, weight: "135", reps: "5")
            #expect(viewModel.restTimer.endsAt == fixedDate.addingTimeInterval(expected))
        }
        #expect(viewModel.activeWorkout?.exercises.map(\.restDuration) == [180, nil, 60])
    }

    /// The global duration is read when the set is saved, not when it is opened.
    @Test func globalDurationChangedMidWorkoutAffectsOnlyExercisesWithoutTheirOwnRest() throws {
        let viewModel = makeViewModel()
        let ids = try startWorkout(viewModel, rests: [180, nil])

        viewModel.beginSet(for: ids[1])
        viewModel.setDraft.weightText = "135"
        viewModel.setDraft.repsText = "5"
        viewModel.restDuration = 45
        viewModel.completeSet()
        #expect(viewModel.restTimer.endsAt == fixedDate.addingTimeInterval(45))

        logSet(viewModel, exerciseID: ids[0], weight: "135", reps: "5")
        #expect(viewModel.restTimer.endsAt == fixedDate.addingTimeInterval(180))
        #expect(viewModel.activeWorkout?.exercises.map(\.restDuration) == [180, nil])
    }

    @Test(arguments: [15.0, -15.0])
    func adjustingARestChangesNeitherTheExerciseNorTheGlobalValue(seconds: TimeInterval) throws {
        let viewModel = makeViewModel()
        let ids = try startWorkout(viewModel, rests: [180, nil])

        for (id, rest) in zip(ids, [180, RestTimer.defaultDuration]) {
            logSet(viewModel, exerciseID: id, weight: "135", reps: "5")
            viewModel.adjustRest(by: seconds)
            #expect(viewModel.restTimer.endsAt == fixedDate.addingTimeInterval(rest + seconds))

            logSet(viewModel, exerciseID: id, weight: "135", reps: "5")
            #expect(viewModel.restTimer.endsAt == fixedDate.addingTimeInterval(rest))
        }
        #expect(viewModel.restDuration == RestTimer.defaultDuration)
        #expect(viewModel.activeWorkout?.exercises.map(\.restDuration) == [180, nil])
    }
}
