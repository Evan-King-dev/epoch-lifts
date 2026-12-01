import Foundation
import Observation
import os
import WorkoutCore

/// Screen state and actions for logging workouts: starting and ending a workout, adding
/// exercises, logging sets, and editing and deleting history (ADR-002, ADR-011).
///
/// Reps always come from the injected `RepCountingService`, so the same ViewModel works
/// with manual input, the Apple Watch or a replayed recording.
@MainActor
@Observable
final class WorkoutViewModel {

    /// Where the user is in logging a set.
    nonisolated enum SetPhase: Equatable {
        /// No set is in progress.
        case notStarted
        /// The user is doing the set; the rep counter is running.
        case lifting(exerciseID: UUID)
        /// The set is done; the user is entering or checking weight and reps.
        case enteringReps(exerciseID: UUID)

        /// The `LoggedExercise` the current set belongs to, or `nil` when no set is in progress.
        var exerciseID: UUID? {
            switch self {
            case .notStarted: nil
            case .lifting(let id), .enteringReps(let id): id
            }
        }
    }

    /// Every workout and the rules for changing them (ADR-011).
    private var history = WorkoutHistory()

    /// All workouts, oldest first. The active workout, if any, is the last one.
    var workouts: [Workout] {
        history.workouts
    }

    private(set) var setPhase: SetPhase = .notStarted

    /// Text in the weight box, in pounds.
    var weightText = ""

    /// Text in the reps box.
    var repsText = ""

    /// Shown when the weight or reps box holds an invalid value.
    private(set) var inputErrorMessage: String?

    /// The ID of the saved set the edit was opened on, or `nil` once it is saved or cancelled.
    /// It can name a set deleted mid-edit; use `editingSet` to tell whether an edit is open.
    private(set) var editingSetID: UUID?

    /// Text in the edit's weight box, in pounds. Separate from `weightText` so an edit never
    /// changes the set being logged.
    var editWeightText = ""

    /// Text in the edit's reps box.
    var editRepsText = ""

    /// Shown when the edit's weight or reps box holds an invalid value.
    private(set) var editErrorMessage: String?

    /// Shown when saved workouts couldn't be read or a save failed.
    private(set) var storageErrorMessage: String?

    /// The rest countdown, started each time a set is saved (ADR-018). Never saved to the
    /// workouts file: if the app is closed mid-rest, the scheduled alert still goes off.
    private(set) var restTimer = RestTimer()

    /// The global rest duration in seconds, for exercises without their own, kept in the
    /// settings store. A change applies from the next rest, not the one running.
    var restDuration: TimeInterval {
        didSet { settings.set(restDuration, forKey: Self.restDurationKey) }
    }

    /// The workout in progress, if any.
    var activeWorkout: Workout? {
        history.activeWorkout
    }

    /// True when no workout is in progress, so a new one can be started.
    var canStartWorkout: Bool {
        history.canStartWorkout
    }

    /// True when the workout in progress has no saved sets, so ending it deletes it.
    var isActiveWorkoutEmpty: Bool {
        history.isActiveWorkoutEmpty
    }

    /// True while a set has been started but not yet saved or cancelled.
    var isSetInProgress: Bool {
        setPhase != .notStarted
    }

    /// The workout with this ID, or `nil` if it no longer exists.
    func workout(id: UUID) -> Workout? {
        history.workout(id: id)
    }

    /// Ended workouts, newest first, for the history list.
    var pastWorkouts: [Workout] {
        history.pastWorkouts
    }

    /// How long after its last activity an active workout counts as forgotten (ADR-011).
    static let forgottenWorkoutCutoff = WorkoutHistory.forgottenWorkoutCutoff

    /// The settings key for `restDuration`. Changing it resets every user's chosen duration.
    static let restDurationKey = "restDurationSeconds"

    private static let cannotReadMessage = "Your saved workouts couldn't be read. New changes won't be saved."
    private static let newerVersionMessage =
        "Your saved workouts are from a newer version of the app. Update the app to see them. New changes won't be saved."
    private static let invalidWeightMessage = "Enter a weight of 0 or more (0 means bodyweight)."
    private static let invalidRepsMessage = "Enter reps as a whole number, 1 or more."

    private let storage: any WorkoutStorage
    private let repCounter: any RepCountingService
    private let restAlert: any RestAlert
    private let settings: UserDefaults
    private let now: () -> Date
    private let logger = Logger(subsystem: "EpochLifts", category: "WorkoutViewModel")

    /// False after a failed load, so unreadable saved data is never overwritten (ADR-008).
    @ObservationIgnored private var canSave = true

    /// - Parameters:
    ///   - storage: Where workouts are loaded from and saved to.
    ///   - repCounter: The source of each set's rep count.
    ///   - restAlert: Tells the user when a rest is over (ADR-018).
    ///   - settings: Where the rest duration is kept. Tests pass an empty store.
    ///   - now: The current time. Injectable so tests can use a fixed date.
    init(
        storage: any WorkoutStorage,
        repCounter: any RepCountingService,
        restAlert: any RestAlert,
        settings: UserDefaults = .standard,
        now: @escaping () -> Date = { .now }
    ) {
        self.storage = storage
        self.repCounter = repCounter
        self.restAlert = restAlert
        self.settings = settings
        self.now = now
        restDuration = RestTimer.clampedDuration(
            settings.object(forKey: Self.restDurationKey) as? TimeInterval ?? RestTimer.defaultDuration
        )

        do {
            history = WorkoutHistory(workouts: try storage.loadWorkouts())
        } catch {
            logger.error("Loading workouts failed: \(String(describing: error), privacy: .public)")
            canSave = false
            if case WorkoutStorageError.unsupportedFormatVersion = error {
                storageErrorMessage = Self.newerVersionMessage
            } else {
                storageErrorMessage = Self.cannotReadMessage
            }
            return
        }
        endForgottenWorkout()
    }

    // MARK: - Workouts

    /// Starts a new workout. Does nothing if one is already in progress.
    func startWorkout() {
        guard history.start(at: now()) else { return }
        save()
    }

    /// Starts a new workout with these exercises, saving once. Unlike `addExercise`, opens no
    /// set. Does nothing if a workout is already in progress (ADR-020).
    func startWorkout(with plannedExercises: [PlannedExercise]) {
        guard history.start(with: plannedExercises, at: now()) else { return }
        save()
    }

    /// Ends the workout in progress. An unfinished set is discarded and the rest stopped.
    /// A workout with no sets is deleted instead of being kept in history.
    func endWorkout() {
        guard history.end(at: now()) else { return }
        cancelSet()
        skipRest()
        save()
    }

    /// Adds an exercise to the workout in progress. With a manual counter, also opens its
    /// first set's weight and reps boxes, unless another set is in progress (ADR-011).
    func addExercise(_ exerciseType: ExerciseType) {
        guard let exerciseID = history.addExercise(exerciseType) else { return }
        save()

        if repCounter.sourceType == .manual {
            beginSet(for: exerciseID)
        }
    }

    /// Ends the workout in progress at its last activity if that was more than
    /// `forgottenWorkoutCutoff` ago, the same way `endWorkout()` does (ADR-011).
    /// Runs after a successful load and whenever the app becomes active, since the app may
    /// stay in memory for days. On launch it runs twice; the second run finds nothing to end.
    func endForgottenWorkout() {
        guard history.endForgottenWorkout(now: now()) else { return }
        logger.info("Ended a forgotten workout at its last activity")
        cancelSet()
        skipRest()
        save()
    }

    // MARK: - Sets

    /// Starts a set for an exercise in the workout in progress and starts the rep counter.
    /// Pre-fills the weight box from the latest set of the same exercise type, in this workout
    /// or otherwise in history (ADR-011); the reps box is pre-filled by `finishSet()`.
    /// A manual counter has nothing to count during the set, so the set goes straight to
    /// entering weight and reps (ADR-011), with both boxes pre-filled.
    func beginSet(for exerciseID: UUID) {
        guard setPhase == .notStarted,
              history.activeExercise(id: exerciseID) != nil
        else { return }

        weightText = history.latestSet(forExerciseID: exerciseID).map { SetInput.text(forWeightLb: $0.weightLb) } ?? ""
        repsText = ""
        inputErrorMessage = nil

        repCounter.reset()
        repCounter.startCounting()
        setPhase = .lifting(exerciseID: exerciseID)

        if repCounter.sourceType == .manual {
            finishSet()
        }
    }

    /// Stops the rep counter and fills the reps box for the user to check.
    /// Uses the counter's count if it counted any reps, otherwise the reps of the latest set
    /// of the same exercise type, in this workout or otherwise in history (ADR-011).
    func finishSet() {
        guard case .lifting(let exerciseID) = setPhase else { return }
        repCounter.stopCounting()

        if repCounter.count > 0 {
            repsText = String(repCounter.count)
        } else if let previousSet = history.latestSet(forExerciseID: exerciseID) {
            repsText = String(previousSet.reps)
        } else {
            repsText = ""
        }
        setPhase = .enteringReps(exerciseID: exerciseID)
    }

    /// Validates the weight and reps boxes, applies the typed reps to the counter, and saves
    /// the set. The saved rep count is read from the counter (ADR-009). Then starts a new
    /// rest of `restDuration(for:)`, replacing any rest still running (ADR-018).
    func completeSet() {
        guard case .enteringReps(let exerciseID) = setPhase else { return }

        guard let weightLb = SetInput.weightLb(from: weightText) else {
            inputErrorMessage = Self.invalidWeightMessage
            return
        }
        guard let reps = SetInput.reps(from: repsText) else {
            inputErrorMessage = Self.invalidRepsMessage
            return
        }
        guard let exercise = history.activeExercise(id: exerciseID) else {
            cancelSet()
            return
        }

        repCounter.correctCount(to: reps)
        let set = LoggedSet(
            reps: repCounter.count,
            weightLb: weightLb,
            completedAt: now(),
            repSource: repCounter.sourceType
        )
        guard history.addSet(set, toExerciseID: exerciseID) else {
            cancelSet()
            return
        }
        save()
        clearSet()
        restAlert.schedule(at: restTimer.start(at: now(), duration: restDuration(for: exercise)))
    }

    /// Discards the set in progress without saving anything.
    func cancelSet() {
        guard setPhase != .notStarted else { return }
        repCounter.stopCounting()
        clearSet()
    }

    // MARK: - Rest

    /// How long the rest after a set of this exercise lasts, in seconds: its own planned rest
    /// limited to the allowed range, otherwise the global duration (ADR-018).
    func restDuration(for exercise: LoggedExercise) -> TimeInterval {
        exercise.effectiveRestDuration(globalDuration: restDuration)
    }

    /// Stops the rest and cancels its alert, whether or not the rest is over.
    /// Does nothing when there is no rest.
    func skipRest() {
        guard restTimer.endsAt != nil else { return }
        restTimer.stop()
        restAlert.cancel()
    }

    /// Moves the end of the running rest and reschedules its alert, or cancels the alert if
    /// that ends the rest now. Does nothing when there is no rest or it is already over.
    /// Never changes the global duration or an exercise's own rest, which are for the rests
    /// that follow (ADR-018).
    func adjustRest(by seconds: TimeInterval) {
        let now = self.now()
        guard let endsAt = restTimer.adjust(by: seconds, now: now) else { return }
        if endsAt > now {
            restAlert.schedule(at: endsAt)
        } else {
            restAlert.cancel()
        }
    }

    // MARK: - Editing saved sets

    /// The saved set being edited, or `nil` when no edit is open or the set no longer exists.
    var editingSet: LoggedSet? {
        editingSetID.flatMap { history.loggedSet(id: $0) }
    }

    /// Opens an edit of a saved set in any workout, filling the edit boxes from it.
    /// Replaces an edit that is already open. Does nothing if no set has this ID.
    ///
    /// Edits change the saved set directly, without the rep counter, so they never affect
    /// the set being logged (ADR-011).
    func beginEdit(setID: UUID) {
        guard let set = history.loggedSet(id: setID) else { return }
        editingSetID = setID
        editWeightText = SetInput.text(forWeightLb: set.weightLb)
        editRepsText = String(set.reps)
        editErrorMessage = nil
    }

    /// Validates the edit boxes like `completeSet()`, then changes the set's weight and reps
    /// and saves. Its ID, completion time and rep source never change. If the set was deleted
    /// while editing, the edit closes without changing or saving anything.
    func saveEdit() {
        guard let setID = editingSetID else { return }
        guard history.loggedSet(id: setID) != nil else {
            cancelEdit()
            return
        }
        guard let weightLb = SetInput.weightLb(from: editWeightText) else {
            editErrorMessage = Self.invalidWeightMessage
            return
        }
        guard let reps = SetInput.reps(from: editRepsText) else {
            editErrorMessage = Self.invalidRepsMessage
            return
        }

        history.editSet(id: setID, weightLb: weightLb, reps: reps)
        save()
        cancelEdit()
    }

    /// Closes the edit without changing anything.
    func cancelEdit() {
        editingSetID = nil
        editWeightText = ""
        editRepsText = ""
        editErrorMessage = nil
    }

    // MARK: - Deleting

    /// Deletes a workout. If it's the workout in progress, its unfinished set is discarded
    /// and the rest stopped.
    func deleteWorkout(id: UUID) {
        if activeWorkout?.id == id {
            cancelSet()
            skipRest()
        }
        history.deleteWorkout(id: id)
        save()
    }

    /// Deletes an exercise and its sets from whichever workout contains it. An ended
    /// workout left with no sets is deleted too.
    func deleteExercise(id: UUID) {
        if setPhase.exerciseID == id {
            cancelSet()
        }
        history.deleteExercise(id: id)
        save()
    }

    /// Deletes a single set from whichever exercise contains it. An ended workout left
    /// with no sets is deleted too.
    func deleteSet(id: UUID) {
        history.deleteSet(id: id)
        save()
    }

    // MARK: - Private

    /// Resets the counter and the input boxes after a set is saved or cancelled.
    private func clearSet() {
        repCounter.reset()
        setPhase = .notStarted
        weightText = ""
        repsText = ""
        inputErrorMessage = nil
    }

    private func save() {
        guard canSave else { return }
        do {
            try storage.saveWorkouts(workouts)
            storageErrorMessage = nil
        } catch {
            logger.error("Saving workouts failed: \(String(describing: error), privacy: .public)")
            storageErrorMessage = "Your last change couldn't be saved."
        }
    }
}
