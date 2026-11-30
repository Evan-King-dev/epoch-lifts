import Foundation
import Testing
import WorkoutCore

private let bench = ExerciseType(id: "bench-press", name: "Bench Press")
private let legPress = ExerciseType(id: "leg-press", name: "Leg Press")

private let pushDay = WorkoutTemplate(name: "Push Day", exercises: [TemplateExercise(exercise: bench)])
private let legDay = WorkoutTemplate(name: "Leg Day", exercises: [TemplateExercise(exercise: legPress)])
private let unknownID = UUID()

private func makeList() -> TemplateList {
    TemplateList(templates: [pushDay, legDay])
}

struct TemplateListTests {

    // MARK: - Init

    @Test func startsEmptyByDefault() {
        #expect(TemplateList().templates.isEmpty)
    }

    /// The rules are never checked on load (ADR-020).
    @Test func initKeepsLoadedTemplatesAsIs() {
        let loaded = [
            WorkoutTemplate(name: "push day", exercises: []),
            WorkoutTemplate(name: "  Push  Day ", exercises: [TemplateExercise(exercise: bench)]),
            WorkoutTemplate(name: "", exercises: [TemplateExercise(exercise: bench, restDuration: -5)]),
        ]
        #expect(TemplateList(templates: loaded).templates == loaded)
    }

    // MARK: - Create

    @Test func createAddsTemplateAtEnd() throws {
        var list = makeList()
        let entries = [TemplateExercise(exercise: legPress, restDuration: 90), TemplateExercise(exercise: bench)]
        let created = try list.create(name: "Full Body", exercises: entries)
        #expect(created.name == "Full Body")
        #expect(created.exercises == entries)
        #expect(list.templates == [pushDay, legDay, created])
    }

    @Test func createGivesEachTemplateANewID() throws {
        var list = TemplateList()
        let first = try list.create(name: "A", exercises: pushDay.exercises)
        let second = try list.create(name: "B", exercises: legDay.exercises)
        #expect(first.id != second.id)
    }

    @Test func createAllowsDuplicateExercises() throws {
        var list = makeList()
        let entries = [TemplateExercise(exercise: bench), TemplateExercise(exercise: bench)]
        let created = try list.create(name: "Bench Twice", exercises: entries)
        #expect(created.exercises.map(\.exercise) == [bench, bench])
        #expect(Set(created.exercises.map(\.id)).count == 2)
    }

    /// Rest durations are clamped when used, never here (ADR-020).
    @Test(arguments: [-5.0, 0.0, 1_000_000.0])
    func createKeepsAnyRestDuration(seconds: TimeInterval) throws {
        var list = makeList()
        let entry = TemplateExercise(exercise: bench, restDuration: seconds)
        let created = try list.create(name: "Rest", exercises: [entry])
        #expect(created.exercises.first?.restDuration == seconds)
    }

    @Test(arguments: ["  Full Body  ", "Full   Body", "\tFull\nBody\n", "Full\u{00A0}Body"])
    func createCleansName(typed: String) throws {
        var list = makeList()
        let created = try list.create(name: typed, exercises: pushDay.exercises)
        #expect(created.name == "Full Body")
    }

    @Test func createKeepsCapitalsAsTyped() throws {
        var list = makeList()
        let created = try list.create(name: "fULL body", exercises: pushDay.exercises)
        #expect(created.name == "fULL body")
    }

    @Test(arguments: ["", "   ", "\n\t"])
    func createRejectsEmptyName(typed: String) {
        var list = makeList()
        #expect(throws: TemplateError.emptyName) {
            try list.create(name: typed, exercises: pushDay.exercises)
        }
        #expect(list == makeList())
    }

    @Test(arguments: ["Push Day", "push day", " PUSH   DAY ", "leg day"])
    func createRejectsUsedName(typed: String) {
        var list = makeList()
        #expect(throws: TemplateError.nameAlreadyUsed) {
            try list.create(name: typed, exercises: pushDay.exercises)
        }
        #expect(list == makeList())
    }

    @Test func loadedNamesAreCleanedBeforeComparing() {
        let loaded = WorkoutTemplate(name: "  Push  Day ", exercises: pushDay.exercises)
        var list = TemplateList(templates: [loaded])
        #expect(throws: TemplateError.nameAlreadyUsed) {
            try list.create(name: "push day", exercises: pushDay.exercises)
        }
    }

    @Test func accentsCountAsDifferent() throws {
        var list = TemplateList()
        _ = try list.create(name: "Resume", exercises: pushDay.exercises)
        _ = try list.create(name: "Résumé", exercises: pushDay.exercises)
        #expect(list.templates.map(\.name) == ["Resume", "Résumé"])
    }

    /// Template names are unique among templates only.
    @Test func createAllowsAnExerciseName() throws {
        var list = makeList()
        let created = try list.create(name: bench.name, exercises: pushDay.exercises)
        #expect(created.name == bench.name)
    }

    @Test func createRejectsNoExercises() {
        var list = makeList()
        #expect(throws: TemplateError.noExercises) {
            try list.create(name: "Full Body", exercises: [])
        }
        #expect(list == makeList())
    }

    // MARK: - Rename

    @Test func renameCleansNameAndChangesNothingElse() throws {
        var list = makeList()
        let didRename = try list.rename(id: pushDay.id, to: "  Chest   Day ")
        #expect(didRename)
        var expected = pushDay
        expected.name = "Chest Day"
        #expect(list.templates == [expected, legDay])
    }

    @Test(arguments: ["Push Day", "push day", "PUSH DAY"])
    func renameMayKeepItsOwnName(typed: String) throws {
        var list = makeList()
        try list.rename(id: pushDay.id, to: typed)
        #expect(list.templates.first?.name == typed)
    }

    @Test(arguments: ["", "   ", "\n\t"])
    func renameRejectsEmptyName(typed: String) {
        var list = makeList()
        #expect(throws: TemplateError.emptyName) { try list.rename(id: pushDay.id, to: typed) }
        #expect(list == makeList())
    }

    @Test(arguments: ["Leg Day", "leg   DAY"])
    func renameRejectsAnotherTemplatesName(typed: String) {
        var list = makeList()
        #expect(throws: TemplateError.nameAlreadyUsed) { try list.rename(id: pushDay.id, to: typed) }
        #expect(list == makeList())
    }

    /// A loaded template with no exercises is still valid, so it can be renamed.
    @Test func renameAllowsALoadedEmptyTemplate() throws {
        let empty = WorkoutTemplate(name: "Empty", exercises: [])
        var list = TemplateList(templates: [empty])
        try list.rename(id: empty.id, to: "Still Empty")
        #expect(list.templates.first?.name == "Still Empty")
        #expect(list.templates.first?.exercises.isEmpty == true)
    }

    /// The name is also invalid, so this checks an unknown ID is reported first.
    @Test(arguments: ["New Name", ""])
    func renameIgnoresUnknownID(typed: String) throws {
        var list = makeList()
        let didRename = try list.rename(id: unknownID, to: typed)
        #expect(!didRename)
        #expect(list == makeList())
    }

    @Test func renameFreesTheOldName() throws {
        var list = makeList()
        try list.rename(id: pushDay.id, to: "Chest Day")
        let created = try list.create(name: "Push Day", exercises: pushDay.exercises)
        #expect(created.id != pushDay.id)
    }

    // MARK: - Change exercises

    /// Reorders, adds a duplicate and sets a rest duration, keeping the existing entry's ID.
    @Test func changeExercisesReplacesThemAndChangesNothingElse() throws {
        var list = makeList()
        let entries = [TemplateExercise(exercise: bench, restDuration: 120)] + pushDay.exercises
        let didChange = try list.changeExercises(id: pushDay.id, to: entries)
        #expect(didChange)
        var expected = pushDay
        expected.exercises = entries
        #expect(list.templates == [expected, legDay])
    }

    @Test func changeExercisesRejectsNone() {
        var list = makeList()
        #expect(throws: TemplateError.noExercises) { try list.changeExercises(id: pushDay.id, to: []) }
        #expect(list == makeList())
    }

    @Test func changeExercisesFillsALoadedEmptyTemplate() throws {
        let empty = WorkoutTemplate(name: "Empty", exercises: [])
        var list = TemplateList(templates: [empty])
        try list.changeExercises(id: empty.id, to: pushDay.exercises)
        #expect(list.templates.first?.exercises == pushDay.exercises)
    }

    /// An empty list is also invalid, so this checks an unknown ID is reported first.
    @Test(arguments: [pushDay.exercises, []])
    func changeExercisesIgnoresUnknownID(exercises: [TemplateExercise]) throws {
        var list = makeList()
        let didChange = try list.changeExercises(id: unknownID, to: exercises)
        #expect(!didChange)
        #expect(list == makeList())
    }

    // MARK: - Delete

    @Test func deleteRemovesOnlyThatTemplate() {
        var list = makeList()
        let didDelete = list.delete(id: pushDay.id)
        #expect(didDelete)
        #expect(list.templates == [legDay])
    }

    @Test func deleteIgnoresUnknownID() {
        var list = makeList()
        let didDelete = list.delete(id: unknownID)
        #expect(!didDelete)
        #expect(list == makeList())
    }

    @Test func deleteFreesTheName() throws {
        var list = makeList()
        list.delete(id: pushDay.id)
        let created = try list.create(name: "Push Day", exercises: pushDay.exercises)
        #expect(list.templates == [legDay, created])
    }
}
