import Testing
import WorkoutCore

struct SetDraftTests {

    /// The message for an invalid weight, taken from a draft with valid reps.
    func weightMessage() -> String? {
        var draft = SetDraft(weightText: "abc", repsText: "5")
        _ = draft.validated()
        return draft.errorMessage
    }

    /// The message for invalid reps, taken from a draft with a valid weight.
    func repsMessage() -> String? {
        var draft = SetDraft(weightText: "135", repsText: "0")
        _ = draft.validated()
        return draft.errorMessage
    }

    @Test func startsWithEmptyBoxesAndNoError() {
        let draft = SetDraft()
        #expect(draft.weightText.isEmpty)
        #expect(draft.repsText.isEmpty)
        #expect(draft.errorMessage == nil)
    }

    @Test func validBoxesReturnNumbers() throws {
        var draft = SetDraft(weightText: " 22.5 ", repsText: "8 ")

        let result = draft.validated()
        let values = try #require(result)

        #expect(values.weightLb == 22.5)
        #expect(values.reps == 8)
        #expect(draft.errorMessage == nil)
    }

    @Test func bodyweightIsValid() {
        var draft = SetDraft(weightText: "0", repsText: "10")
        let result = draft.validated()
        #expect(result?.weightLb == 0)
    }

    @Test(arguments: ["", "abc", "-5", "nan"])
    func invalidWeightIsRejected(weight: String) {
        var draft = SetDraft(weightText: weight, repsText: "5")

        let result = draft.validated()
        #expect(result == nil)
        #expect(draft.errorMessage != nil)
        #expect(draft.errorMessage == weightMessage())
    }

    @Test(arguments: ["", "0", "-1", "2.5", "x"])
    func invalidRepsAreRejected(reps: String) {
        var draft = SetDraft(weightText: "135", repsText: reps)

        let result = draft.validated()
        #expect(result == nil)
        #expect(draft.errorMessage != nil)
        #expect(draft.errorMessage == repsMessage())
    }

    @Test func weightAndRepsMessagesDiffer() {
        #expect(weightMessage() != repsMessage())
    }

    @Test func weightIsCheckedBeforeReps() {
        var draft = SetDraft(weightText: "abc", repsText: "0")

        let result = draft.validated()
        #expect(result == nil)
        #expect(draft.errorMessage == weightMessage())
    }

    @Test func fixingTheBoxesClearsTheError() {
        var draft = SetDraft(weightText: "abc", repsText: "5")
        _ = draft.validated()

        draft.weightText = "135"

        let result = draft.validated()
        #expect(result != nil)
        #expect(draft.errorMessage == nil)
    }

    @Test func typingDoesNotClearTheErrorBeforeTheNextSave() {
        var draft = SetDraft(weightText: "abc", repsText: "5")
        _ = draft.validated()

        draft.weightText = "135"

        #expect(draft.errorMessage != nil)
    }
}
