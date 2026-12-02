import Foundation
import Testing
import WorkoutCore

/// Fixed times so results never depend on when the tests run.
private let start = Date(timeIntervalSince1970: 1_800_000_000)
private let day: TimeInterval = 24 * 60 * 60

private let bench = ExerciseType.defaults[0]
private let squat = ExerciseType(id: "squat-test", name: "Squat")

private func makeSet(reps: Int = 8, weightLb: Double = 135, at date: Date) -> LoggedSet {
    LoggedSet(reps: reps, weightLb: weightLb, completedAt: date, repSource: .manual)
}

/// A workout started at `startedAt` holding these exercises, ended 20 minutes later unless active.
private func makeWorkout(
    startedAt: Date,
    isActive: Bool = false,
    exercises: [LoggedExercise]
) -> Workout {
    Workout(
        startedAt: startedAt,
        endedAt: isActive ? nil : startedAt.addingTimeInterval(1200),
        exercises: exercises
    )
}

struct ExerciseHistoryTests {

    // MARK: - Sessions

    @Test func noSetsOfTheTypeGivesNoSessionsOrRecords() {
        let workout = makeWorkout(startedAt: start, exercises: [
            LoggedExercise(exercise: squat, sets: [makeSet(at: start)]),
        ])
        let history = ExerciseHistory(exerciseTypeID: bench.id, workouts: [workout])
        #expect(history.sessions.isEmpty)
        #expect(history.lastSession == nil)
        #expect(history.heaviestSet == nil)
        #expect(history.mostRepsSet == nil)
    }

    @Test func sessionsAreNewestWorkoutFirst() {
        let older = makeWorkout(startedAt: start, exercises: [
            LoggedExercise(exercise: bench, sets: [makeSet(at: start)]),
        ])
        let newer = makeWorkout(startedAt: start + day, exercises: [
            LoggedExercise(exercise: bench, sets: [makeSet(at: start + day)]),
        ])
        let history = ExerciseHistory(exerciseTypeID: bench.id, workouts: [older, newer])
        #expect(history.sessions.map(\.workoutID) == [newer.id, older.id])
        #expect(history.sessions.map(\.workoutStartedAt) == [start + day, start])
    }

    @Test func renamedCopiesMatchByID() {
        let renamed = ExerciseType(id: bench.id, name: "Old Bench Name")
        let set = makeSet(at: start)
        let workout = makeWorkout(startedAt: start, exercises: [
            LoggedExercise(exercise: renamed, sets: [set]),
            LoggedExercise(exercise: squat, sets: [makeSet(at: start + 60)]),
        ])
        let history = ExerciseHistory(exerciseTypeID: bench.id, workouts: [workout])
        #expect(history.sessions.count == 1)
        #expect(history.sessions.first?.sets == [set])
    }

    @Test func twoCopiesInOneWorkoutAreMergedInCompletionOrder() {
        let first = makeSet(at: start)
        let second = makeSet(at: start + 60)
        let third = makeSet(at: start + 120)
        let fourth = makeSet(at: start + 180)
        let workout = makeWorkout(startedAt: start, exercises: [
            LoggedExercise(exercise: bench, sets: [first, fourth]),
            LoggedExercise(exercise: squat, sets: [makeSet(at: start + 90)]),
            LoggedExercise(exercise: bench, sets: [second, third]),
        ])
        let history = ExerciseHistory(exerciseTypeID: bench.id, workouts: [workout])
        #expect(history.sessions.count == 1)
        #expect(history.sessions.first?.sets.map(\.id) == [first, second, third, fourth].map(\.id))
    }

    @Test func emptyCopiesAreSkipped() {
        let onlyEmptyCopy = makeWorkout(startedAt: start, exercises: [
            LoggedExercise(exercise: bench),
            LoggedExercise(exercise: squat, sets: [makeSet(at: start)]),
        ])
        let set = makeSet(at: start + day)
        let emptyAndFullCopies = makeWorkout(startedAt: start + day, exercises: [
            LoggedExercise(exercise: bench),
            LoggedExercise(exercise: bench, sets: [set]),
        ])
        let history = ExerciseHistory(exerciseTypeID: bench.id, workouts: [onlyEmptyCopy, emptyAndFullCopies])
        #expect(history.sessions.map(\.workoutID) == [emptyAndFullCopies.id])
        #expect(history.sessions.first?.sets == [set])
    }

    @Test func activeWorkoutIsIncludedAndMarkedActive() {
        let ended = makeWorkout(startedAt: start, exercises: [
            LoggedExercise(exercise: bench, sets: [makeSet(at: start)]),
        ])
        let active = makeWorkout(startedAt: start + day, isActive: true, exercises: [
            LoggedExercise(exercise: bench, sets: [makeSet(at: start + day)]),
        ])
        let history = ExerciseHistory(exerciseTypeID: bench.id, workouts: [ended, active])
        #expect(history.sessions.map(\.workoutID) == [active.id, ended.id])
        #expect(history.sessions.map(\.isActive) == [true, false])
    }

    @Test func activeWorkoutWithOnlyAnEmptyCopyHasNoSession() {
        let active = makeWorkout(startedAt: start, isActive: true, exercises: [
            LoggedExercise(exercise: bench),
        ])
        let history = ExerciseHistory(exerciseTypeID: bench.id, workouts: [active])
        #expect(history.sessions.isEmpty)
    }

    // MARK: - Last time

    @Test func lastSessionIsTheNewestEndedOne() {
        let older = makeWorkout(startedAt: start, exercises: [
            LoggedExercise(exercise: bench, sets: [makeSet(at: start)]),
        ])
        let newer = makeWorkout(startedAt: start + day, exercises: [
            LoggedExercise(exercise: bench, sets: [makeSet(at: start + day)]),
        ])
        let active = makeWorkout(startedAt: start + 2 * day, isActive: true, exercises: [
            LoggedExercise(exercise: bench, sets: [makeSet(at: start + 2 * day)]),
        ])
        let history = ExerciseHistory(exerciseTypeID: bench.id, workouts: [older, newer, active])
        #expect(history.lastSession?.workoutID == newer.id)
    }

    @Test func lastSessionIsNilWhenOnlyTheActiveWorkoutHasSets() {
        let active = makeWorkout(startedAt: start, isActive: true, exercises: [
            LoggedExercise(exercise: bench, sets: [makeSet(at: start)]),
        ])
        let history = ExerciseHistory(exerciseTypeID: bench.id, workouts: [active])
        #expect(history.sessions.count == 1)
        #expect(history.lastSession == nil)
    }

    // MARK: - Personal records

    @Test func recordsPointToTheirSetAndWorkout() {
        let light = makeSet(reps: 12, weightLb: 135, at: start)
        let heavy = makeSet(reps: 3, weightLb: 225, at: start + day)
        let older = makeWorkout(startedAt: start, exercises: [LoggedExercise(exercise: bench, sets: [light])])
        let newer = makeWorkout(startedAt: start + day, exercises: [LoggedExercise(exercise: bench, sets: [heavy])])
        let history = ExerciseHistory(exerciseTypeID: bench.id, workouts: [older, newer])

        #expect(history.heaviestSet == PersonalRecord(set: heavy, workoutID: newer.id, workoutStartedAt: start + day))
        #expect(history.mostRepsSet == PersonalRecord(set: light, workoutID: older.id, workoutStartedAt: start))
    }

    @Test func recordsIncludeTheActiveWorkout() {
        let ended = makeWorkout(startedAt: start, exercises: [
            LoggedExercise(exercise: bench, sets: [makeSet(reps: 5, weightLb: 135, at: start)]),
        ])
        let best = makeSet(reps: 10, weightLb: 185, at: start + day)
        let active = makeWorkout(startedAt: start + day, isActive: true, exercises: [
            LoggedExercise(exercise: bench, sets: [best]),
        ])
        let history = ExerciseHistory(exerciseTypeID: bench.id, workouts: [ended, active])
        #expect(history.heaviestSet?.set == best)
        #expect(history.mostRepsSet?.set == best)
    }

    @Test func heaviestTieGoesToMoreReps() {
        let fewer = makeSet(reps: 3, weightLb: 225, at: start)
        let more = makeSet(reps: 5, weightLb: 225, at: start + 60)
        let workout = makeWorkout(startedAt: start, exercises: [
            LoggedExercise(exercise: bench, sets: [fewer, more]),
        ])
        let history = ExerciseHistory(exerciseTypeID: bench.id, workouts: [workout])
        #expect(history.heaviestSet?.set == more)
    }

    @Test func mostRepsTieGoesToHeavierWeight() {
        let lighter = makeSet(reps: 10, weightLb: 135, at: start)
        let heavier = makeSet(reps: 10, weightLb: 155, at: start + 60)
        let workout = makeWorkout(startedAt: start, exercises: [
            LoggedExercise(exercise: bench, sets: [lighter, heavier]),
        ])
        let history = ExerciseHistory(exerciseTypeID: bench.id, workouts: [workout])
        #expect(history.mostRepsSet?.set == heavier)
    }

    @Test func fullTieGoesToTheEarliestSet() {
        let first = makeSet(reps: 5, weightLb: 225, at: start)
        let repeated = makeSet(reps: 5, weightLb: 225, at: start + day)
        let older = makeWorkout(startedAt: start, exercises: [LoggedExercise(exercise: bench, sets: [first])])
        let newer = makeWorkout(startedAt: start + day, exercises: [LoggedExercise(exercise: bench, sets: [repeated])])
        let history = ExerciseHistory(exerciseTypeID: bench.id, workouts: [older, newer])
        #expect(history.heaviestSet?.set == first)
        #expect(history.mostRepsSet?.set == first)
    }

    @Test func bodyweightOnlyHasNoHeaviestSet() {
        let best = makeSet(reps: 15, weightLb: 0, at: start + 60)
        let workout = makeWorkout(startedAt: start, exercises: [
            LoggedExercise(exercise: bench, sets: [makeSet(reps: 10, weightLb: 0, at: start), best]),
        ])
        let history = ExerciseHistory(exerciseTypeID: bench.id, workouts: [workout])
        #expect(history.heaviestSet == nil)
        #expect(history.mostRepsSet?.set == best)
    }

    @Test func zeroRepsOnlyHasNoMostRepsSet() {
        let workout = makeWorkout(startedAt: start, exercises: [
            LoggedExercise(exercise: bench, sets: [makeSet(reps: 0, weightLb: 135, at: start)]),
        ])
        let history = ExerciseHistory(exerciseTypeID: bench.id, workouts: [workout])
        #expect(history.mostRepsSet == nil)
        #expect(history.heaviestSet != nil)
    }

    // MARK: - Built from WorkoutHistory

    @Test func workoutHistoryBuildsItFromItsWorkouts() {
        let workout = makeWorkout(startedAt: start, exercises: [
            LoggedExercise(exercise: bench, sets: [makeSet(at: start)]),
        ])
        let workoutHistory = WorkoutHistory(workouts: [workout])
        #expect(workoutHistory.exerciseHistory(forTypeID: bench.id)
            == ExerciseHistory(exerciseTypeID: bench.id, workouts: [workout]))
    }

    @Test func recordsUpdateAfterAnEdit() {
        let set = makeSet(reps: 5, weightLb: 225, at: start)
        let other = makeSet(reps: 8, weightLb: 185, at: start + 60)
        var workoutHistory = WorkoutHistory(workouts: [makeWorkout(startedAt: start, exercises: [
            LoggedExercise(exercise: bench, sets: [set, other]),
        ])])
        #expect(workoutHistory.exerciseHistory(forTypeID: bench.id).heaviestSet?.set.id == set.id)

        workoutHistory.editSet(id: set.id, weightLb: 135, reps: 10)

        let stats = workoutHistory.exerciseHistory(forTypeID: bench.id)
        #expect(stats.heaviestSet?.set.id == other.id)
        #expect(stats.mostRepsSet?.set.id == set.id)
        #expect(stats.mostRepsSet?.set.reps == 10)
    }

    @Test func recordsAndSessionsUpdateAfterADelete() {
        let best = makeSet(reps: 5, weightLb: 225, at: start + day)
        let older = makeWorkout(startedAt: start, exercises: [
            LoggedExercise(exercise: bench, sets: [makeSet(reps: 8, weightLb: 185, at: start)]),
        ])
        let newer = makeWorkout(startedAt: start + day, exercises: [
            LoggedExercise(exercise: bench, sets: [best]),
        ])
        var workoutHistory = WorkoutHistory(workouts: [older, newer])
        #expect(workoutHistory.exerciseHistory(forTypeID: bench.id).lastSession?.workoutID == newer.id)

        workoutHistory.deleteSet(id: best.id)

        let stats = workoutHistory.exerciseHistory(forTypeID: bench.id)
        #expect(stats.sessions.map(\.workoutID) == [older.id])
        #expect(stats.lastSession?.workoutID == older.id)
        #expect(stats.heaviestSet?.set.weightLb == 185)
    }
}
