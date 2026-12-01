import Foundation
import Testing
import WorkoutCore

private let bench = ExerciseType(id: "bench-press", name: "Bench Press")
private let legPress = ExerciseType(id: "leg-press", name: "Leg Press")
private let unknownID = UUID()
private let defaultRest: TimeInterval = 90

/// Two bench entries, so changes must find the entry by ID, and out-of-range rests.
private let mixed = WorkoutTemplate(name: "Mixed", exercises: [
    TemplateExercise(exercise: bench, restDuration: 180),
    TemplateExercise(exercise: legPress),
    TemplateExercise(exercise: bench, restDuration: 5000),
    TemplateExercise(exercise: legPress, restDuration: -5),
])

/// A draft with one exercise per letter, so an order can be written as a string.
private func makeDraft(letters: String) -> TemplateDraft {
    TemplateDraft(template: WorkoutTemplate(
        name: "Letters",
        exercises: letters.map { TemplateExercise(exercise: ExerciseType(id: String($0), name: String($0))) }
    ))
}

private func letters(in draft: TemplateDraft) -> String {
    draft.exercises.map(\.exercise.id).joined()
}

struct TemplateDraftTests {

    // MARK: - Opening

    @Test func draftFromATemplateKeepsEverything() {
        let draft = TemplateDraft(template: mixed)
        #expect(draft.templateID == mixed.id)
        #expect(draft.name == "Mixed")
        #expect(draft.exercises == mixed.exercises)
        #expect(draft.exercises.map(\.id) == mixed.exercises.map(\.id))
        #expect(draft.exercises.map(\.restDuration) == [180, nil, 5000, -5])
    }

    @Test func newDraftIsEmpty() {
        let draft = TemplateDraft(template: nil)
        #expect(draft.templateID == nil)
        #expect(draft.name.isEmpty)
        #expect(draft.exercises.isEmpty)
    }

    // MARK: - Adding

    @Test func addMakesANewEntryAtTheEndWithNoRest() throws {
        var draft = TemplateDraft(template: mixed)
        draft.addExercise(bench)

        #expect(draft.exercises.count == 5)
        #expect(Array(draft.exercises.prefix(4)) == mixed.exercises)
        let added = try #require(draft.exercises.last)
        #expect(added.exercise == bench)
        #expect(added.restDuration == nil)
        #expect(!mixed.exercises.map(\.id).contains(added.id))
    }

    @Test func addingTheSameExerciseTwiceMakesTwoEntries() {
        var draft = TemplateDraft(template: nil)
        draft.addExercise(bench)
        draft.addExercise(bench)
        #expect(draft.exercises.map(\.exercise) == [bench, bench])
        #expect(draft.exercises[0].id != draft.exercises[1].id)
    }

    // MARK: - Rest to show

    @Test func restToShowIsClampedAndNilWithoutOwnRest() {
        let draft = TemplateDraft(template: mixed)
        #expect(mixed.exercises.map { draft.restToShow(for: $0.id) } == [180, nil, 600, 15])
        #expect(draft.restToShow(for: unknownID) == nil)
    }

    // MARK: - No accidental changes

    @Test func readingTheRestToShowChangesNothing() {
        let draft = TemplateDraft(template: mixed)
        for entry in mixed.exercises {
            _ = draft.restToShow(for: entry.id)
        }
        #expect(draft.exercises == mixed.exercises)
    }

    @Test func renamingChangesNoEntry() {
        var draft = TemplateDraft(template: mixed)
        draft.name = "Other"
        #expect(draft.exercises == mixed.exercises)
        #expect(draft.templateID == mixed.id)
    }

    @Test func addingMovingAndRemovingChangeNoStoredRest() {
        var draft = TemplateDraft(template: mixed)
        draft.addExercise(bench)
        draft.moveExercises(fromOffsets: [3], toOffset: 0)
        draft.removeExercises(atOffsets: [2])

        // Order was 180, nil, 5000, -5, nil; then -5, 180, nil, 5000, nil; then entry 2 left.
        #expect(Array(draft.exercises.prefix(3)) == [mixed.exercises[3], mixed.exercises[0], mixed.exercises[2]])
        #expect(draft.exercises.map(\.restDuration) == [-5, 180, 5000, nil])
    }

    // MARK: - Own rest

    @Test func turningOwnRestOnStartsAtTheDefaultAndOffStoresNil() {
        var draft = TemplateDraft(template: mixed)
        let id = mixed.exercises[1].id

        draft.setHasOwnRest(true, for: id, startingAt: defaultRest)
        #expect(draft.exercises.map(\.restDuration) == [180, defaultRest, 5000, -5])

        draft.setHasOwnRest(false, for: id, startingAt: defaultRest)
        #expect(draft.exercises == mixed.exercises)
    }

    @Test func turningOwnRestOffThenOnGivesTheDefault() {
        var draft = TemplateDraft(template: mixed)
        let id = mixed.exercises[0].id
        draft.setHasOwnRest(false, for: id, startingAt: defaultRest)
        draft.setHasOwnRest(true, for: id, startingAt: defaultRest)
        #expect(draft.exercises.map(\.restDuration) == [defaultRest, nil, 5000, -5])
    }

    @Test func turningOwnRestOnTwiceChangesNothing() {
        var draft = TemplateDraft(template: mixed)
        for entry in [mixed.exercises[0], mixed.exercises[2], mixed.exercises[3]] {
            draft.setHasOwnRest(true, for: entry.id, startingAt: defaultRest)
        }
        #expect(draft.exercises == mixed.exercises)

        draft.setHasOwnRest(true, for: mixed.exercises[1].id, startingAt: defaultRest)
        draft.setHasOwnRest(true, for: mixed.exercises[1].id, startingAt: 300)
        #expect(draft.exercises[1].restDuration == defaultRest)
    }

    @Test func ownRestIgnoresUnknownID() {
        var draft = TemplateDraft(template: mixed)
        draft.setHasOwnRest(true, for: unknownID, startingAt: defaultRest)
        draft.setHasOwnRest(false, for: unknownID, startingAt: defaultRest)
        #expect(draft == TemplateDraft(template: mixed))
    }

    // MARK: - Setting a rest

    /// The other bench entry keeps its own rest.
    @Test func setRestChangesOnlyThatEntry() {
        var draft = TemplateDraft(template: mixed)
        draft.setRest(240, for: mixed.exercises[2].id)
        #expect(draft.exercises.map(\.restDuration) == [180, nil, 240, -5])
        #expect(draft.exercises.map(\.id) == mixed.exercises.map(\.id))
    }

    @Test func setRestDoesNothingWhenOwnRestIsOff() {
        var draft = TemplateDraft(template: mixed)
        draft.setRest(240, for: mixed.exercises[1].id)
        #expect(draft == TemplateDraft(template: mixed))
    }

    @Test func setRestIgnoresUnknownID() {
        var draft = TemplateDraft(template: mixed)
        draft.setRest(240, for: unknownID)
        #expect(draft == TemplateDraft(template: mixed))
    }

    // MARK: - Moving

    /// The destination is an index in the array before the move.
    @Test(arguments: [
        // Down, up, to the first place and to the last.
        Move(start: "abc", offsets: [0], destination: 2, expected: "bac"),
        Move(start: "abc", offsets: [2], destination: 1, expected: "acb"),
        Move(start: "abc", offsets: [2], destination: 0, expected: "cab"),
        Move(start: "abc", offsets: [0], destination: 3, expected: "bca"),
        // Several at once, from before and after the destination.
        Move(start: "abcd", offsets: [0, 2], destination: 4, expected: "bdac"),
        Move(start: "abcd", offsets: [1, 3], destination: 0, expected: "bdac"),
        Move(start: "abcd", offsets: [0, 3], destination: 2, expected: "badc"),
        // Nothing moves.
        Move(start: "abc", offsets: [1], destination: 1, expected: "abc"),
        Move(start: "abc", offsets: [1], destination: 2, expected: "abc"),
        Move(start: "abc", offsets: [0], destination: 0, expected: "abc"),
        Move(start: "abc", offsets: [2], destination: 3, expected: "abc"),
        Move(start: "abc", offsets: [], destination: 1, expected: "abc"),
        Move(start: "abcd", offsets: [1, 2], destination: 1, expected: "abcd"),
    ])
    func moveFollowsTheOffsetRule(move: Move) {
        var draft = makeDraft(letters: move.start)
        let entriesBefore = draft.exercises

        draft.moveExercises(fromOffsets: move.offsets, toOffset: move.destination)

        #expect(letters(in: draft) == move.expected)
        #expect(Set(draft.exercises) == Set(entriesBefore))
    }

    /// One move and the order it gives.
    struct Move: Sendable {
        let start: String
        let offsets: IndexSet
        let destination: Int
        let expected: String
    }

    // MARK: - Removing

    @Test(arguments: [
        ([0], "bcd"),
        ([3], "abc"),
        ([0, 2], "bd"),
        ([0, 1, 2, 3], ""),
    ] as [(IndexSet, String)])
    func removeKeepsTheOthersInOrder(offsets: IndexSet, expected: String) {
        var draft = makeDraft(letters: "abcd")
        draft.removeExercises(atOffsets: offsets)
        #expect(letters(in: draft) == expected)
    }

    // MARK: - Ready to save

    @Test(arguments: [("Leg", true, true), ("", true, false), (" \n ", true, false), ("Leg", false, false)])
    func readyToSaveNeedsANameAndAnExercise(name: String, hasExercise: Bool, expected: Bool) {
        var draft = TemplateDraft(template: nil)
        draft.name = name
        if hasExercise {
            draft.addExercise(bench)
        }
        #expect(draft.isReadyToSave == expected)
    }
}
