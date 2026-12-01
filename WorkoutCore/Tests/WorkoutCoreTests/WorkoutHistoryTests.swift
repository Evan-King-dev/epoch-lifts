import Foundation
import Testing
import WorkoutCore

/// Fixed times so results never depend on when the tests run.
private let start = Date(timeIntervalSince1970: 1_800_000_000)
private let cutoff = WorkoutHistory.forgottenWorkoutCutoff

private let bench = ExerciseType.defaults[0]
private let squat = ExerciseType(id: "squat-test", name: "Squat")

private func makeSet(reps: Int = 8, weightLb: Double = 135, at date: Date = start) -> LoggedSet {
    LoggedSet(reps: reps, weightLb: weightLb, completedAt: date, repSource: .manual)
}

/// Exercises to start a workout with, none with a planned rest.
private func planned(_ exerciseTypes: [ExerciseType]) -> [PlannedExercise] {
    exerciseTypes.map { PlannedExercise(exercise: $0, restDuration: nil) }
}

/// A history with one active workout holding one bench exercise, and that exercise's ID.
/// - Parameter pastWorkouts: Workouts that come before the active one.
private func activeHistory(
    after pastWorkouts: [Workout] = [],
    sets: [LoggedSet] = []
) -> (WorkoutHistory, UUID) {
    let exercise = LoggedExercise(exercise: bench, sets: sets)
    let workout = Workout(startedAt: start, exercises: [exercise])
    return (WorkoutHistory(workouts: pastWorkouts + [workout]), exercise.id)
}

/// An ended workout holding one exercise.
private func endedWorkout(
    of exerciseType: ExerciseType = bench,
    startedAt: Date,
    sets: [LoggedSet]
) -> Workout {
    Workout(
        startedAt: startedAt,
        endedAt: startedAt.addingTimeInterval(1200),
        exercises: [LoggedExercise(exercise: exerciseType, sets: sets)]
    )
}

struct WorkoutHistoryTests {

    // MARK: - Init and lookups

    @Test func initKeepsLoadedWorkoutsAsIs() {
        let empty = Workout(startedAt: start, endedAt: start.addingTimeInterval(60))
        let history = WorkoutHistory(workouts: [empty])
        #expect(history.workouts == [empty])
    }

    @Test func activeWorkoutIsTheLastActiveOne() {
        let ended = Workout(startedAt: start, endedAt: start.addingTimeInterval(60))
        let active = Workout(startedAt: start.addingTimeInterval(120))
        let history = WorkoutHistory(workouts: [ended, active])
        #expect(history.activeWorkout == active)
        #expect(!history.canStartWorkout)
    }

    @Test func noActiveWorkoutWhenAllEnded() {
        let ended = Workout(startedAt: start, endedAt: start.addingTimeInterval(60))
        let history = WorkoutHistory(workouts: [ended])
        #expect(history.activeWorkout == nil)
        #expect(history.canStartWorkout)
        #expect(!history.isActiveWorkoutEmpty)
    }

    @Test func isActiveWorkoutEmptyFollowsSets() {
        let (empty, _) = activeHistory()
        #expect(empty.isActiveWorkoutEmpty)
        let (withSet, _) = activeHistory(sets: [makeSet()])
        #expect(!withSet.isActiveWorkoutEmpty)
    }

    @Test func pastWorkoutsAreEndedOnlyNewestFirst() {
        let older = Workout(startedAt: start, endedAt: start.addingTimeInterval(60))
        let newer = Workout(startedAt: start.addingTimeInterval(1000), endedAt: start.addingTimeInterval(1060))
        let active = Workout(startedAt: start.addingTimeInterval(2000))
        let history = WorkoutHistory(workouts: [older, newer, active])
        #expect(history.pastWorkouts == [newer, older])
    }

    @Test func workoutLookupByID() {
        let workout = Workout(startedAt: start)
        let history = WorkoutHistory(workouts: [workout])
        #expect(history.workout(id: workout.id) == workout)
        #expect(history.workout(id: UUID()) == nil)
    }

    @Test func activeExerciseLookupOnlySearchesTheActiveWorkout() {
        let endedExercise = LoggedExercise(exercise: bench, sets: [makeSet()])
        let ended = Workout(startedAt: start, endedAt: start.addingTimeInterval(60), exercises: [endedExercise])
        let activeExercise = LoggedExercise(exercise: bench)
        let active = Workout(startedAt: start.addingTimeInterval(120), exercises: [activeExercise])
        let history = WorkoutHistory(workouts: [ended, active])
        #expect(history.activeExercise(id: activeExercise.id) == activeExercise)
        #expect(history.activeExercise(id: endedExercise.id) == nil)
    }

    @Test func loggedSetLookupSearchesEveryWorkout() {
        let set = makeSet()
        let ended = Workout(
            startedAt: start,
            endedAt: start.addingTimeInterval(60),
            exercises: [LoggedExercise(exercise: bench, sets: [set])]
        )
        let history = WorkoutHistory(workouts: [ended, Workout(startedAt: start.addingTimeInterval(120))])
        #expect(history.loggedSet(id: set.id) == set)
        #expect(history.loggedSet(id: UUID()) == nil)
    }

    // MARK: - Start

    @Test func startAddsAnActiveWorkout() {
        var history = WorkoutHistory()
        let changed = history.start(at: start)
        #expect(changed)
        #expect(history.workouts.count == 1)
        #expect(history.activeWorkout?.startedAt == start)
    }

    @Test func startWhileActiveReturnsFalseAndChangesNothing() {
        var (history, _) = activeHistory()
        let before = history
        let changed = history.start(at: start.addingTimeInterval(60))
        #expect(!changed)
        #expect(history == before)
    }

    // MARK: - Start with exercises (ADR-020)

    @Test func startWithExercisesKeepsOrderAndDuplicates() throws {
        var history = WorkoutHistory()
        let changed = history.start(with: planned([squat, bench, squat]), at: start)
        #expect(changed)
        #expect(history.workouts.count == 1)
        let workout = try #require(history.activeWorkout)
        #expect(workout.startedAt == start)
        #expect(workout.exercises.map(\.exercise) == [squat, bench, squat])
        #expect(workout.exercises.allSatisfy { $0.sets.isEmpty })
    }

    /// A reused exercise ID would let deleting an exercise remove another workout's sets.
    /// Starts twice from the same template, after a workout already saved from it.
    @Test func startWithExercisesMakesEveryIDNew() throws {
        let entries = [squat, bench, squat].map { TemplateExercise(exercise: $0) }
        let saved = Workout(
            startedAt: start.addingTimeInterval(-3600),
            endedAt: start.addingTimeInterval(-1800),
            exercises: entries.map { LoggedExercise(exercise: $0.exercise, sets: [makeSet()]) }
        )
        var history = WorkoutHistory(workouts: [saved])

        history.start(with: planned(entries.map(\.exercise)), at: start)
        let first = try #require(history.activeWorkout)
        for exercise in first.exercises {
            let added = history.addSet(makeSet(), toExerciseID: exercise.id)
            #expect(added)
        }
        history.end(at: start.addingTimeInterval(60))
        history.start(with: planned(entries.map(\.exercise)), at: start.addingTimeInterval(120))

        #expect(history.workouts.count == 3)
        #expect(Set(history.workouts.map(\.id)).count == 3)
        let exerciseIDs = history.workouts.flatMap(\.exercises).map(\.id)
        #expect(Set(exerciseIDs).count == 9)
        #expect(Set(exerciseIDs).isDisjoint(with: entries.map(\.id)))
    }

    @Test func deletingAStartedExerciseLeavesOtherWorkoutsUnchanged() throws {
        let saved = endedWorkout(startedAt: start.addingTimeInterval(-3600), sets: [makeSet()])
        var history = WorkoutHistory(workouts: [saved])
        history.start(with: planned([bench, bench]), at: start)
        let exercises = try #require(history.activeWorkout).exercises

        history.deleteExercise(id: exercises[0].id)

        #expect(history.workouts[0] == saved)
        #expect(history.activeWorkout?.exercises == [exercises[1]])
    }

    @Test func startWithExercisesWhileActiveReturnsFalseAndChangesNothing() {
        var (history, _) = activeHistory(sets: [makeSet()])
        let before = history
        let changed = history.start(with: planned([squat]), at: start.addingTimeInterval(60))
        #expect(!changed)
        #expect(history == before)
    }

    /// A template loaded with no exercises can still be started.
    @Test func startWithNoExercisesAddsAnEmptyWorkout() throws {
        var history = WorkoutHistory()
        let changed = history.start(with: [], at: start)
        #expect(changed)
        #expect(try #require(history.activeWorkout).exercises.isEmpty)
    }

    @Test func startWithExercisesKeepsSavedWorkouts() {
        let saved = endedWorkout(startedAt: start.addingTimeInterval(-3600), sets: [makeSet()])
        var history = WorkoutHistory(workouts: [saved])
        history.start(with: planned([bench]), at: start)
        #expect(history.workouts.count == 2)
        #expect(history.workouts[0] == saved)
    }

    // MARK: - Planned rest (ADR-007)

    /// Covers duplicates with different rests, and nil kept as nil.
    @Test func startWithExercisesCopiesEachRest() throws {
        var history = WorkoutHistory()
        history.start(
            with: [
                PlannedExercise(exercise: squat, restDuration: 180),
                PlannedExercise(exercise: bench, restDuration: nil),
                PlannedExercise(exercise: squat, restDuration: 60.5),
            ],
            at: start
        )
        let exercises = try #require(history.activeWorkout).exercises
        #expect(exercises.map(\.exercise) == [squat, bench, squat])
        #expect(exercises.map(\.restDuration) == [180, nil, 60.5])
    }

    /// Rest is clamped when used, never when stored.
    @Test(arguments: [-5, 0, 1, 100_000])
    func startWithExercisesStoresOutOfRangeRestUnchanged(seconds: TimeInterval) {
        var history = WorkoutHistory()
        history.start(with: [PlannedExercise(exercise: bench, restDuration: seconds)], at: start)
        #expect(history.activeWorkout?.exercises.map(\.restDuration) == [seconds])
    }

    /// Added by hand, so no rest, even for an exercise type that has one in this workout.
    @Test func addExerciseHasNoRestAndChangesNoOther() throws {
        var history = WorkoutHistory()
        history.start(with: [PlannedExercise(exercise: bench, restDuration: 180)], at: start)
        let added = history.addExercise(bench)
        #expect(added != nil)
        #expect(history.activeWorkout?.exercises.map(\.restDuration) == [180, nil])
    }

    @Test func setChangesAndEndingKeepRest() throws {
        var history = WorkoutHistory()
        history.start(with: [PlannedExercise(exercise: bench, restDuration: 180)], at: start)
        let exerciseID = try #require(history.activeWorkout?.exercises.first).id
        let kept = makeSet()
        let deleted = makeSet()
        for set in [kept, deleted] {
            let added = history.addSet(set, toExerciseID: exerciseID)
            #expect(added)
        }
        history.editSet(id: kept.id, weightLb: 145, reps: 6)
        history.deleteSet(id: deleted.id)
        history.end(at: start.addingTimeInterval(60))

        #expect(history.pastWorkouts.first?.exercises.map(\.restDuration) == [180])
    }

    // MARK: - End

    @Test func endSetsEndDateAndKeepsWorkoutWithSets() {
        var (history, _) = activeHistory(sets: [makeSet()])
        let end = start.addingTimeInterval(3600)
        let changed = history.end(at: end)
        #expect(changed)
        #expect(history.workouts.count == 1)
        #expect(history.workouts[0].endedAt == end)
        #expect(history.activeWorkout == nil)
    }

    @Test func endDeletesAnEmptyWorkout() {
        var (history, _) = activeHistory()
        let changed = history.end(at: start.addingTimeInterval(60))
        #expect(changed)
        #expect(history.workouts.isEmpty)
    }

    @Test func endWithNoActiveWorkoutReturnsFalseAndChangesNothing() {
        let ended = Workout(
            startedAt: start,
            endedAt: start.addingTimeInterval(60),
            exercises: [LoggedExercise(exercise: bench, sets: [makeSet()])]
        )
        var history = WorkoutHistory(workouts: [ended])
        let before = history
        let changed = history.end(at: start.addingTimeInterval(120))
        #expect(!changed)
        #expect(history == before)
    }

    // MARK: - Forgotten workouts

    @Test func forgottenWorkoutEndsAtLastSet() {
        let lastSetAt = start.addingTimeInterval(600)
        var (history, _) = activeHistory(sets: [makeSet(at: start), makeSet(at: lastSetAt)])
        let changed = history.endForgottenWorkout(now: lastSetAt.addingTimeInterval(cutoff + 1))
        #expect(changed)
        #expect(history.workouts[0].endedAt == lastSetAt)
    }

    @Test func forgottenEmptyWorkoutIsDeleted() {
        var (history, _) = activeHistory()
        let changed = history.endForgottenWorkout(now: start.addingTimeInterval(cutoff + 1))
        #expect(changed)
        #expect(history.workouts.isEmpty)
    }

    @Test func workoutAtExactlyTheCutoffIsNotForgotten() {
        var (history, _) = activeHistory(sets: [makeSet()])
        let before = history
        let changed = history.endForgottenWorkout(now: start.addingTimeInterval(cutoff))
        #expect(!changed)
        #expect(history == before)
    }

    @Test func forgottenCheckWithNoActiveWorkoutReturnsFalse() {
        var history = WorkoutHistory()
        let changed = history.endForgottenWorkout(now: start.addingTimeInterval(cutoff * 10))
        #expect(!changed)
        #expect(history.workouts.isEmpty)
    }

    @Test func cutoffIsFourHours() {
        #expect(cutoff == 4 * 60 * 60)
    }

    // MARK: - Exercises and sets

    @Test func addExerciseReturnsTheNewID() throws {
        var history = WorkoutHistory()
        history.start(at: start)
        let newID = history.addExercise(bench)
        let id = try #require(newID)
        #expect(history.activeWorkout?.exercises.map(\.id) == [id])
        #expect(history.activeWorkout?.exercises.first?.exercise == bench)
    }

    @Test func addExerciseWithNoActiveWorkoutReturnsNil() {
        var history = WorkoutHistory()
        #expect(history.addExercise(bench) == nil)
        #expect(history.workouts.isEmpty)
    }

    @Test func addSetAppendsToTheExercise() {
        var (history, exerciseID) = activeHistory()
        let set = makeSet()
        let changed = history.addSet(set, toExerciseID: exerciseID)
        #expect(changed)
        #expect(history.activeExercise(id: exerciseID)?.sets == [set])
    }

    @Test func addSetToMissingExerciseReturnsFalse() {
        var (history, _) = activeHistory()
        let before = history
        let changed = history.addSet(makeSet(), toExerciseID: UUID())
        #expect(!changed)
        #expect(history == before)
    }

    @Test func addSetToAnExerciseInAnEndedWorkoutReturnsFalse() {
        let exercise = LoggedExercise(exercise: bench, sets: [makeSet()])
        let ended = Workout(startedAt: start, endedAt: start.addingTimeInterval(60), exercises: [exercise])
        var history = WorkoutHistory(workouts: [ended])
        let before = history
        let changed = history.addSet(makeSet(), toExerciseID: exercise.id)
        #expect(!changed)
        #expect(history == before)
    }

    @Test func editSetChangesOnlyWeightAndReps() {
        let set = makeSet(reps: 8, weightLb: 135)
        var (history, _) = activeHistory(sets: [set])
        history.editSet(id: set.id, weightLb: 145, reps: 6)
        let edited = history.loggedSet(id: set.id)
        #expect(edited?.weightLb == 145)
        #expect(edited?.reps == 6)
        #expect(edited?.completedAt == set.completedAt)
        #expect(edited?.repSource == set.repSource)
    }

    @Test func editMissingSetChangesNothing() {
        var (history, _) = activeHistory(sets: [makeSet()])
        let before = history
        history.editSet(id: UUID(), weightLb: 1, reps: 1)
        #expect(history == before)
    }

    // MARK: - Pre-fill

    @Test func latestSetIsNewestAcrossCopiesOfTheSameType() {
        let older = makeSet(reps: 5, at: start)
        let newer = makeSet(reps: 3, at: start.addingTimeInterval(300))
        let first = LoggedExercise(exercise: bench, sets: [newer])
        let renamedCopy = LoggedExercise(exercise: ExerciseType(id: bench.id, name: "Renamed"), sets: [older])
        let other = LoggedExercise(exercise: squat, sets: [makeSet(at: start.addingTimeInterval(900))])
        let workout = Workout(startedAt: start, exercises: [first, renamedCopy, other])
        let history = WorkoutHistory(workouts: [workout])
        #expect(history.latestSet(forExerciseID: renamedCopy.id) == newer)
    }

    @Test func latestSetIsFromThisWorkoutBeforeAnyOther() {
        let past = endedWorkout(startedAt: start, sets: [makeSet(weightLb: 225, at: start)])
        let current = makeSet(weightLb: 135, at: start.addingTimeInterval(1000))
        let (history, exerciseID) = activeHistory(after: [past], sets: [current])
        #expect(history.latestSet(forExerciseID: exerciseID) == current)
    }

    /// With the clock set back during a workout, its sets are dated before older workouts' sets.
    @Test func latestSetIsFromThisWorkoutWhenClockWasSetBack() {
        let past = endedWorkout(startedAt: start, sets: [makeSet(weightLb: 225, at: start)])
        let current = makeSet(weightLb: 135, at: start.addingTimeInterval(-3600))
        let (history, exerciseID) = activeHistory(after: [past], sets: [current])
        #expect(history.latestSet(forExerciseID: exerciseID) == current)
    }

    @Test func latestSetInAnotherCopyInThisWorkoutComesBeforeOtherWorkouts() {
        let past = endedWorkout(startedAt: start, sets: [makeSet(weightLb: 225, at: start)])
        let current = makeSet(weightLb: 135, at: start.addingTimeInterval(-3600))
        let firstCopy = LoggedExercise(exercise: bench, sets: [current])
        let emptyCopy = LoggedExercise(exercise: bench)
        let active = Workout(startedAt: start, exercises: [firstCopy, emptyCopy])
        let history = WorkoutHistory(workouts: [past, active])
        #expect(history.latestSet(forExerciseID: emptyCopy.id) == current)
    }

    /// The newest set isn't always in the last workout in the list, or the last set in its
    /// workout, so the lookup can't rely on order.
    @Test func latestSetInOtherWorkoutsIsNewestByCompletedAt() {
        let newest = makeSet(weightLb: 225, at: start.addingTimeInterval(600))
        let first = endedWorkout(startedAt: start, sets: [newest, makeSet(at: start.addingTimeInterval(300))])
        let second = endedWorkout(startedAt: start, sets: [makeSet(at: start.addingTimeInterval(500))])
        let (history, exerciseID) = activeHistory(after: [first, second])
        #expect(history.latestSet(forExerciseID: exerciseID) == newest)
    }

    @Test func latestSetInOtherWorkoutsHasNoAgeLimit() {
        let old = makeSet(at: start.addingTimeInterval(-5 * 365 * 24 * 60 * 60))
        let past = endedWorkout(startedAt: old.completedAt, sets: [old])
        let (history, exerciseID) = activeHistory(after: [past])
        #expect(history.latestSet(forExerciseID: exerciseID) == old)
    }

    @Test func latestSetInOtherWorkoutsMatchesByTypeIDNotName() {
        let renamed = ExerciseType(id: bench.id, name: "Renamed")
        let sameName = ExerciseType(id: "other-test", name: bench.name)
        let match = makeSet(at: start)
        let past = endedWorkout(of: renamed, startedAt: start, sets: [match])
        let other = endedWorkout(of: sameName, startedAt: start, sets: [makeSet(at: start.addingTimeInterval(900))])
        let (history, exerciseID) = activeHistory(after: [past, other])
        #expect(history.latestSet(forExerciseID: exerciseID) == match)
    }

    @Test func latestSetIsNilWhenExerciseWasNeverLogged() {
        let past = endedWorkout(of: squat, startedAt: start, sets: [makeSet()])
        let (history, exerciseID) = activeHistory(after: [past])
        #expect(history.latestSet(forExerciseID: exerciseID) == nil)
    }

    @Test func latestSetUsesEditedValuesOfMostRecentSet() {
        let older = makeSet(at: start)
        let newest = makeSet(at: start.addingTimeInterval(300))
        let past = endedWorkout(startedAt: start, sets: [older, newest])
        var (history, exerciseID) = activeHistory(after: [past])
        history.editSet(id: newest.id, weightLb: 145, reps: 6)
        let latest = history.latestSet(forExerciseID: exerciseID)
        #expect(latest?.id == newest.id)
        #expect(latest?.weightLb == 145)
        #expect(latest?.reps == 6)
    }

    /// Editing keeps `completedAt`, so an edited older set doesn't become the latest.
    @Test func editingOlderSetDoesNotMakeItLatest() {
        let older = makeSet(at: start)
        let newest = makeSet(at: start.addingTimeInterval(300))
        let past = endedWorkout(startedAt: start, sets: [older, newest])
        var (history, exerciseID) = activeHistory(after: [past])
        history.editSet(id: older.id, weightLb: 145, reps: 6)
        #expect(history.latestSet(forExerciseID: exerciseID) == newest)
    }

    @Test func deletingMostRecentSetFallsBackToTheOneBefore() {
        let older = makeSet(at: start)
        let newest = makeSet(at: start.addingTimeInterval(300))
        let first = endedWorkout(startedAt: start, sets: [older])
        let second = endedWorkout(startedAt: start, sets: [newest])
        var (history, exerciseID) = activeHistory(after: [first, second])
        history.deleteSet(id: newest.id)
        #expect(history.latestSet(forExerciseID: exerciseID) == older)
    }

    @Test func deletingOnlySetInThisWorkoutFallsBackToOtherWorkouts() {
        let pastSet = makeSet(weightLb: 225, at: start)
        let past = endedWorkout(startedAt: start, sets: [pastSet])
        let current = makeSet(at: start.addingTimeInterval(1000))
        var (history, exerciseID) = activeHistory(after: [past], sets: [current])
        history.deleteSet(id: current.id)
        #expect(history.latestSet(forExerciseID: exerciseID) == pastSet)
    }

    @Test func latestSetForMissingExerciseIsNil() {
        let (history, _) = activeHistory(sets: [makeSet()])
        #expect(history.latestSet(forExerciseID: UUID()) == nil)
    }

    // MARK: - Deleting

    @Test func deleteWorkoutRemovesIt() {
        let workout = Workout(startedAt: start)
        var history = WorkoutHistory(workouts: [workout])
        history.deleteWorkout(id: workout.id)
        #expect(history.workouts.isEmpty)
    }

    @Test func deleteExerciseRemovesItAndItsSets() {
        var (history, exerciseID) = activeHistory(sets: [makeSet()])
        history.deleteExercise(id: exerciseID)
        #expect(history.activeWorkout?.exercises.isEmpty == true)
    }

    @Test func deleteLastExerciseOfEndedWorkoutDeletesTheWorkout() {
        let exercise = LoggedExercise(exercise: bench, sets: [makeSet()])
        let ended = Workout(startedAt: start, endedAt: start.addingTimeInterval(60), exercises: [exercise])
        var history = WorkoutHistory(workouts: [ended])
        history.deleteExercise(id: exercise.id)
        #expect(history.workouts.isEmpty)
    }

    @Test func deleteLastSetOfEndedWorkoutDeletesTheWorkout() {
        let set = makeSet()
        let ended = Workout(
            startedAt: start,
            endedAt: start.addingTimeInterval(60),
            exercises: [LoggedExercise(exercise: bench, sets: [set])]
        )
        var history = WorkoutHistory(workouts: [ended])
        history.deleteSet(id: set.id)
        #expect(history.workouts.isEmpty)
    }

    @Test func deleteLastSetOfActiveWorkoutKeepsTheWorkout() {
        let set = makeSet()
        var (history, exerciseID) = activeHistory(sets: [set])
        history.deleteSet(id: set.id)
        #expect(history.workouts.count == 1)
        #expect(history.activeExercise(id: exerciseID)?.sets.isEmpty == true)
    }

    @Test func deleteSetKeepsOtherSets() {
        let kept = makeSet(reps: 5)
        let deleted = makeSet(reps: 6)
        var (history, exerciseID) = activeHistory(sets: [kept, deleted])
        history.deleteSet(id: deleted.id)
        #expect(history.activeExercise(id: exerciseID)?.sets == [kept])
    }
}
