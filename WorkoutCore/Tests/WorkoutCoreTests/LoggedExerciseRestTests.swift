import Foundation
import Testing
import WorkoutCore

/// Tests for which rest applies to an exercise (ADR-018).
struct LoggedExerciseRestTests {

    @Test func ownRestIsUsedOverTheGlobalDuration() {
        let exercise = LoggedExercise(exercise: ExerciseType.defaults[0], restDuration: 180)
        #expect(exercise.effectiveRestDuration(globalDuration: 60) == 180)
    }

    @Test(arguments: [15.0, 120, 600])
    func noRestOfItsOwnUsesTheGlobalDuration(globalDuration: TimeInterval) {
        let exercise = LoggedExercise(exercise: ExerciseType.defaults[0])
        #expect(exercise.effectiveRestDuration(globalDuration: globalDuration) == globalDuration)
    }

    /// Values that can only come from a file, since the app's controls stay in range.
    @Test(arguments: [(-5.0, 15.0), (0, 15), (14, 15), (15, 15), (600, 600), (601, 600), (5000, 600)])
    func ownRestIsClampedButStoredUnchanged(stored: TimeInterval, expected: TimeInterval) {
        let exercise = LoggedExercise(exercise: ExerciseType.defaults[0], restDuration: stored)
        #expect(exercise.effectiveRestDuration(globalDuration: 120) == expected)
        #expect(exercise.restDuration == stored)
    }
}
