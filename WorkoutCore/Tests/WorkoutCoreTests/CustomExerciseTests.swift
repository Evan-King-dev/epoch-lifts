import Testing
import WorkoutCore

struct CustomExerciseTests {

    /// Saved workouts refer to these IDs, so the format must never change (ADR-019).
    @Test func customIDIsPrefixAndLowercaseUUID() {
        let exercise = ExerciseType.makeCustom(name: "Hack Squat")
        let format = #/custom-[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/#
        #expect(exercise.id.wholeMatch(of: format) != nil, "Bad ID: \(exercise.id)")
    }

    @Test func makeCustomKeepsName() {
        #expect(ExerciseType.makeCustom(name: "Hack Squat").name == "Hack Squat")
    }

    @Test func sameNameGetsDifferentIDs() {
        #expect(ExerciseType.makeCustom(name: "Hack Squat").id != ExerciseType.makeCustom(name: "Hack Squat").id)
    }

    @Test func startsNotArchivedAndUsesExerciseID() {
        let exercise = ExerciseType.makeCustom(name: "Hack Squat")
        let entry = CustomExercise(exercise: exercise)
        #expect(!entry.isArchived)
        #expect(entry.id == exercise.id)
    }
}
