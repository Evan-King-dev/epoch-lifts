import Foundation
import Testing
import WorkoutCore
@testable import EpochLifts

/// Tests for the rest timer and per-exercise rest (ADR-018).
@MainActor
struct WorkoutViewModelRestTests: WorkoutViewModelTestSupport {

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
