import Foundation

/// One workout's sets of a single exercise type, from every copy of it in that workout.
public struct ExerciseSession: Hashable, Sendable {
    public let workoutID: UUID
    public let workoutStartedAt: Date

    /// True when the workout is still in progress.
    public let isActive: Bool

    /// Sets from every copy of the exercise in the workout, in completion order. Never empty.
    public let sets: [LoggedSet]

    public init(workoutID: UUID, workoutStartedAt: Date, isActive: Bool, sets: [LoggedSet]) {
        self.workoutID = workoutID
        self.workoutStartedAt = workoutStartedAt
        self.isActive = isActive
        self.sets = sets
    }
}

/// A best set for an exercise type, with the workout it was done in.
public struct PersonalRecord: Hashable, Sendable {
    public let set: LoggedSet
    public let workoutID: UUID
    public let workoutStartedAt: Date

    public init(set: LoggedSet, workoutID: UUID, workoutStartedAt: Date) {
        self.set = set
        self.workoutID = workoutID
        self.workoutStartedAt = workoutStartedAt
    }
}

/// Every session and personal record of one exercise type, derived from saved workouts each
/// time it is built and never stored, so edits and deletes are always reflected.
///
/// Types match on their stable ID, so renamed copies count (ADR-006, ADR-007). The workout in
/// progress counts towards sessions and records but is never "last time".
public struct ExerciseHistory: Equatable, Sendable {
    public let exerciseTypeID: String

    /// One session per workout with sets of this type, newest workout first by `startedAt`.
    public let sessions: [ExerciseSession]

    /// - Parameters:
    ///   - exerciseTypeID: The `ExerciseType.id` to collect.
    ///   - workouts: Workouts in any order, active or ended.
    public init(exerciseTypeID: String, workouts: [Workout]) {
        self.exerciseTypeID = exerciseTypeID
        self.sessions = workouts
            .sorted { $0.startedAt > $1.startedAt }
            .compactMap { workout in
                let sets = workout.exercises
                    .filter { $0.exercise.id == exerciseTypeID }
                    .flatMap(\.sets)
                    .sorted { $0.completedAt < $1.completedAt }
                guard !sets.isEmpty else { return nil }
                return ExerciseSession(
                    workoutID: workout.id,
                    workoutStartedAt: workout.startedAt,
                    isActive: workout.isActive,
                    sets: sets
                )
            }
    }

    /// The newest ended session ("last time"), or `nil` if there is none.
    public var lastSession: ExerciseSession? {
        sessions.first { !$0.isActive }
    }

    /// The heaviest set; ties go to more reps. `nil` if every set is bodyweight (0 lb).
    public var heaviestSet: PersonalRecord? {
        bestSet { ($0.weightLb, $0.reps) > ($1.weightLb, $1.reps) }
            .flatMap { $0.set.weightLb > 0 ? $0 : nil }
    }

    /// The set with the most reps; ties go to the heavier weight. `nil` if every set has 0 reps.
    public var mostRepsSet: PersonalRecord? {
        bestSet { ($0.reps, $0.weightLb) > ($1.reps, $1.weightLb) }
            .flatMap { $0.set.reps > 0 ? $0 : nil }
    }

    /// The set no other set beats, across every session. A full tie goes to the earliest set,
    /// so a record shows when it was first reached.
    private func bestSet(isBetter: (LoggedSet, LoggedSet) -> Bool) -> PersonalRecord? {
        let records = sessions
            .flatMap { session in
                session.sets.map {
                    PersonalRecord(set: $0, workoutID: session.workoutID, workoutStartedAt: session.workoutStartedAt)
                }
            }
            .sorted { $0.set.completedAt < $1.set.completedAt }
        return records.reduce(nil) { best, candidate in
            guard let best else { return candidate }
            return isBetter(candidate.set, best.set) ? candidate : best
        }
    }
}

extension WorkoutHistory {
    /// Sessions and personal records for one exercise type across every saved workout,
    /// including the one in progress.
    public func exerciseHistory(forTypeID exerciseTypeID: String) -> ExerciseHistory {
        ExerciseHistory(exerciseTypeID: exerciseTypeID, workouts: workouts)
    }
}
