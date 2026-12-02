import Foundation
import Testing
import WorkoutCore
@testable import EpochLifts

@MainActor
struct TemplateListViewModelTests {

    let bench = ExerciseType.defaults[0]
    let squat = ExerciseType(id: "custom-squat", name: "Hack Squat")
    let renamedSquat = ExerciseType(id: "custom-squat", name: "Pendulum Squat")

    /// A template of squat, bench, squat.
    let legDay: WorkoutTemplate
    let pushDay: WorkoutTemplate

    init() {
        legDay = WorkoutTemplate(
            name: "Leg Day",
            exercises: [squat, bench, squat].map { TemplateExercise(exercise: $0) }
        )
        pushDay = WorkoutTemplate(name: "Push Day", exercises: [TemplateExercise(exercise: bench)])
    }

    /// - Parameter currentVersion: The lookup. Defaults to one that finds nothing.
    func makeViewModel(
        storage: any TemplateStorage = InMemoryTemplateStorage(),
        currentVersion: @escaping (ExerciseType) -> ExerciseType = { $0 }
    ) -> TemplateListViewModel {
        TemplateListViewModel(storage: storage, currentVersion: currentVersion)
    }

    /// A lookup in which the squat has been renamed.
    func lookupWithRenamedSquat() -> (ExerciseType) -> ExerciseType {
        let renamedSquat = renamedSquat
        return { $0.id == renamedSquat.id ? renamedSquat : $0 }
    }

    func makeWorkoutViewModel(storage: any WorkoutStorage = InMemoryWorkoutStorage()) -> WorkoutViewModel {
        WorkoutViewModel(
            storage: storage,
            repCounter: FakeRepCounter(),
            restAlert: FakeRestAlert(),
            settings: makeTestSettings()
        )
    }

    /// An ended workout with these exercises. Only the first has a set.
    func endedWorkout(of exercises: [ExerciseType]) -> Workout {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let set = LoggedSet(reps: 5, weightLb: 135, completedAt: start, repSource: .manual)
        return Workout(
            startedAt: start,
            endedAt: start.addingTimeInterval(1200),
            exercises: exercises.enumerated().map { index, exercise in
                LoggedExercise(exercise: exercise, sets: index == 0 ? [set] : [])
            }
        )
    }

    // MARK: - Loading

    @Test func startsEmptyWhenNothingIsSaved() {
        let viewModel = makeViewModel()
        #expect(viewModel.templates.isEmpty)
        #expect(viewModel.canChangeTemplates)
        #expect(viewModel.loadErrorMessage == nil)
        #expect(viewModel.changeErrorMessage == nil)
    }

    @Test func loadsTemplatesInOrder() {
        let viewModel = makeViewModel(storage: InMemoryTemplateStorage(templates: [legDay, pushDay]))
        #expect(viewModel.templates == [legDay, pushDay])
    }

    @Test func failedLoadShowsErrorAndTurnsChangesOff() {
        let viewModel = makeViewModel(storage: FailingTemplateStorage(loadFails: true))
        #expect(viewModel.templates.isEmpty)
        #expect(viewModel.loadErrorMessage != nil)
        #expect(!viewModel.canChangeTemplates)
    }

    @Test(arguments: Change.allCases)
    func changeAfterFailedLoadNeverSaves(change: Change) {
        let storage = FailingTemplateStorage(templates: [legDay], loadFails: true)
        let viewModel = makeViewModel(storage: storage)

        #expect(!apply(change, to: viewModel))

        #expect(storage.saveCallCount == 0)
        #expect(storage.templates == [legDay])
        #expect(viewModel.templates.isEmpty)
        #expect(viewModel.changeErrorMessage == viewModel.loadErrorMessage)
    }

    // MARK: - Current names

    @Test func plannedExercisesUseTheLookupInOrderAndKeepDuplicates() {
        let storage = FailingTemplateStorage(templates: [legDay])
        let viewModel = makeViewModel(storage: storage, currentVersion: lookupWithRenamedSquat())

        #expect(viewModel.plannedExercises(in: legDay) == planned([renamedSquat, bench, renamedSquat]))

        #expect(viewModel.templates == [legDay])
        #expect(storage.saveCallCount == 0)
    }

    @Test func templateWithNoExercisesHasNoPlannedExercises() {
        let empty = WorkoutTemplate(name: "Empty", exercises: [])
        let viewModel = makeViewModel(storage: InMemoryTemplateStorage(templates: [empty]))
        #expect(viewModel.templates == [empty])
        #expect(viewModel.plannedExercises(in: empty).isEmpty)
    }

    /// The real lookup: a rename changes what is shown, never the saved copy, and archiving
    /// changes nothing.
    @Test func renamingAndArchivingInTheCatalogue() {
        let catalogue = ExerciseCatalogueViewModel(
            storage: InMemoryExerciseStorage(customExercises: [CustomExercise(exercise: squat)])
        )
        let storage = InMemoryTemplateStorage(templates: [legDay])
        let viewModel = makeViewModel(storage: storage) { catalogue.currentVersion(of: $0) }
        #expect(viewModel.plannedExercises(in: legDay) == planned([squat, bench, squat]))

        #expect(catalogue.renameExercise(id: squat.id, to: renamedSquat.name))
        #expect(catalogue.archiveExercise(id: squat.id))

        #expect(viewModel.plannedExercises(in: legDay) == planned([renamedSquat, bench, renamedSquat]))
        #expect(storage.loadTemplates() == [legDay])
    }

    // MARK: - Starting

    @Test func startingUsesCurrentNamesAndNewIDs() throws {
        let viewModel = makeViewModel(
            storage: InMemoryTemplateStorage(templates: [legDay]),
            currentVersion: lookupWithRenamedSquat()
        )
        let workouts = makeWorkoutViewModel()

        workouts.startWorkout(with: viewModel.plannedExercises(in: legDay))

        let exercises = try #require(workouts.activeWorkout).exercises
        #expect(exercises.map(\.exercise) == [renamedSquat, bench, renamedSquat])
        #expect(Set(exercises.map(\.id)).isDisjoint(with: legDay.exercises.map(\.id)))
        #expect(viewModel.templates == [legDay])
    }

    /// The entries' order, duplicates and rests are kept, nil and out-of-range values included.
    @Test func plannedExercisesPairCurrentNamesWithEachEntrysRest() {
        let template = WorkoutTemplate(
            name: "Leg Day",
            exercises: [
                TemplateExercise(exercise: squat, restDuration: 180),
                TemplateExercise(exercise: bench),
                TemplateExercise(exercise: squat, restDuration: -5),
            ]
        )
        let viewModel = makeViewModel(
            storage: InMemoryTemplateStorage(templates: [template]),
            currentVersion: lookupWithRenamedSquat()
        )

        #expect(viewModel.plannedExercises(in: template) == [
            PlannedExercise(exercise: renamedSquat, restDuration: 180),
            PlannedExercise(exercise: bench, restDuration: nil),
            PlannedExercise(exercise: renamedSquat, restDuration: -5),
        ])
        #expect(viewModel.templates == [template])
    }

    // MARK: - Creating

    @Test func createSavesEveryExerciseInOrder() throws {
        let storage = InMemoryTemplateStorage(templates: [pushDay])
        let viewModel = makeViewModel(storage: storage)
        let workout = endedWorkout(of: [squat, bench, squat])

        #expect(viewModel.createTemplate(name: "  Leg   Day ", from: workout))

        #expect(viewModel.templates.count == 2)
        #expect(viewModel.templates[0] == pushDay)
        let created = try #require(viewModel.templates.last)
        #expect(created.name == "Leg Day")
        #expect(created.exercises.map(\.exercise) == [squat, bench, squat])
        #expect(storage.loadTemplates() == viewModel.templates)
        #expect(viewModel.changeErrorMessage == nil)
    }

    /// Nil and out-of-range values are stored as they are (ADR-020).
    @Test func createCopiesEachExercisesRestUnchangedInOrder() throws {
        let storage = InMemoryTemplateStorage()
        let viewModel = makeViewModel(storage: storage, currentVersion: lookupWithRenamedSquat())
        var workout = endedWorkout(of: [squat, bench, squat, bench, squat])
        let rests: [TimeInterval?] = [180, nil, 60, -5, 5000]
        for (index, rest) in rests.enumerated() {
            workout.exercises[index].restDuration = rest
        }

        #expect(viewModel.createTemplate(name: "Leg Day", from: workout))

        let created = try #require(storage.loadTemplates().first)
        #expect(created.exercises.map(\.restDuration) == rests)
        #expect(created.exercises.map(\.exercise) == [renamedSquat, bench, renamedSquat, bench, renamedSquat])
    }

    /// Template to workout to new template.
    @Test func restsSurviveARoundTripThroughAWorkout() throws {
        let rests: [TimeInterval?] = [180, nil, 60, -5, 5000]
        let original = WorkoutTemplate(
            name: "Mixed",
            exercises: zip([squat, bench, squat, bench, squat], rests).map {
                TemplateExercise(exercise: $0, restDuration: $1)
            }
        )
        let viewModel = makeViewModel(storage: InMemoryTemplateStorage(templates: [original]))
        let workouts = makeWorkoutViewModel()

        workouts.startWorkout(with: viewModel.plannedExercises(in: original))
        let exerciseID = try #require(workouts.activeWorkout?.exercises.first?.id)
        workouts.beginSet(for: exerciseID)
        workouts.setDraft.weightText = "135"
        workouts.setDraft.repsText = "5"
        workouts.completeSet()
        workouts.endWorkout()
        let ended = try #require(workouts.pastWorkouts.first)
        #expect(viewModel.createTemplate(name: "Copy", from: ended))

        let copy = try #require(viewModel.templates.last)
        #expect(copy.name == "Copy")
        #expect(copy.exercises.map(\.restDuration) == rests)
        #expect(copy.exercises.map(\.exercise) == original.exercises.map(\.exercise))
    }

    @Test func createStoresCurrentNames() throws {
        let viewModel = makeViewModel(currentVersion: lookupWithRenamedSquat())

        #expect(viewModel.createTemplate(name: "Leg Day", from: endedWorkout(of: [squat, bench])))

        let created = try #require(viewModel.templates.first)
        #expect(created.exercises.map(\.exercise) == [renamedSquat, bench])
    }

    @Test func createSharesNoIDWithTheWorkout() throws {
        let viewModel = makeViewModel()
        let workout = endedWorkout(of: [bench, bench])

        #expect(viewModel.createTemplate(name: "Push Day", from: workout))

        let created = try #require(viewModel.templates.first)
        let templateIDs = [created.id] + created.exercises.map(\.id)
        let workoutIDs = [workout.id] + workout.exercises.map(\.id)
        #expect(Set(templateIDs + workoutIDs).count == 6)
    }

    @Test func workoutInProgressCannotBeSavedAsTemplate() {
        let storage = FailingTemplateStorage()
        let viewModel = makeViewModel(storage: storage)
        let active = Workout(startedAt: .now, exercises: [LoggedExercise(exercise: bench)])

        #expect(!viewModel.createTemplate(name: "Push Day", from: active))

        #expect(viewModel.templates.isEmpty)
        #expect(storage.saveCallCount == 0)
    }

    @Test(arguments: ["", "   ", "leg  day"])
    func invalidNameShowsErrorAndSavesNothing(name: String) {
        let storage = FailingTemplateStorage(templates: [legDay])
        let viewModel = makeViewModel(storage: storage)

        #expect(!viewModel.createTemplate(name: name, from: endedWorkout(of: [bench])))

        #expect(viewModel.changeErrorMessage != nil)
        #expect(storage.saveCallCount == 0)
        #expect(viewModel.templates == [legDay])
    }

    @Test func eachRuleErrorHasItsOwnMessage() throws {
        let viewModel = makeViewModel(storage: InMemoryTemplateStorage(templates: [legDay]))

        var messages: Set<String> = []
        let cases: [(String, [ExerciseType])] = [("", [bench]), ("Leg Day", [bench]), ("New", [])]
        for (name, exercises) in cases {
            #expect(!viewModel.createTemplate(name: name, from: endedWorkout(of: exercises)))
            messages.insert(try #require(viewModel.changeErrorMessage))
        }
        #expect(messages.count == 3)
    }

    // MARK: - Saving a new draft

    /// A draft of a new template.
    func newDraft(name: String, exercises: [ExerciseType]) -> TemplateDraft {
        var draft = TemplateDraft(template: nil)
        draft.name = name
        for exercise in exercises {
            draft.addExercise(exercise)
        }
        return draft
    }

    @Test func savingANewDraftAddsTheTemplateAtTheEnd() throws {
        let storage = InMemoryTemplateStorage(templates: [pushDay])
        let viewModel = makeViewModel(storage: storage)
        let draft = newDraft(name: "  Leg   Day ", exercises: [squat, bench, squat])

        #expect(viewModel.saveDraft(draft))

        #expect(viewModel.templates.count == 2)
        #expect(viewModel.templates[0] == pushDay)
        let created = try #require(viewModel.templates.last)
        #expect(created.name == "Leg Day")
        #expect(created.exercises == draft.exercises)
        #expect(created.exercises.map(\.exercise) == [squat, bench, squat])
        #expect(storage.loadTemplates() == viewModel.templates)
    }

    @Test(arguments: [("", true), ("leg  day", true), ("New", false)])
    func invalidNewDraftShowsErrorAndSavesNothing(name: String, hasExercise: Bool) {
        let storage = FailingTemplateStorage(templates: [legDay])
        let viewModel = makeViewModel(storage: storage)
        let draft = newDraft(name: name, exercises: hasExercise ? [bench] : [])

        #expect(!viewModel.saveDraft(draft))

        #expect(viewModel.changeErrorMessage != nil)
        #expect(storage.saveCallCount == 0)
        #expect(viewModel.templates == [legDay])
    }

    // MARK: - Draft names

    @Test(arguments: [("", true), ("  \n", true), ("a", false), (" Leg Day ", false)])
    func nameWithOnlySpacesIsEmpty(name: String, isEmpty: Bool) {
        #expect(makeViewModel().isNameEmpty(name) == isEmpty)
    }

    // MARK: - Saving a changed draft

    /// The bench entry has its own rest.
    func templateWithRest() -> WorkoutTemplate {
        WorkoutTemplate(name: "Mixed", exercises: [
            TemplateExercise(exercise: squat),
            TemplateExercise(exercise: bench, restDuration: 180),
            TemplateExercise(exercise: squat, restDuration: 60),
        ])
    }

    /// Renamed exercises don't change the kept copies either.
    @Test func changeKeepsEntriesThroughReorderRemoveAndAdd() throws {
        let template = templateWithRest()
        let storage = FailingTemplateStorage(templates: [template, pushDay])
        let viewModel = makeViewModel(storage: storage, currentVersion: lookupWithRenamedSquat())
        var draft = TemplateDraft(template: template)
        draft.name = " Upper   Body "
        draft.removeExercises(atOffsets: [0])
        draft.moveExercises(fromOffsets: [1], toOffset: 0)
        draft.addExercise(bench)
        let added = try #require(draft.exercises.last)

        #expect(viewModel.saveDraft(draft))

        var expected = template
        expected.name = "Upper Body"
        expected.exercises = [template.exercises[2], template.exercises[1], added]
        #expect(viewModel.templates == [expected, pushDay])
        #expect(viewModel.templates[0].exercises.map(\.restDuration) == [60, 180, nil])
        #expect(viewModel.templates[0].exercises.map(\.exercise) == [squat, bench, bench])
        #expect(storage.templates == [expected, pushDay])
        #expect(storage.saveCallCount == 1)
        #expect(viewModel.changeErrorMessage == nil)
    }

    /// An out-of-range rest survives an edit that doesn't touch it (ADR-020).
    @Test func renamingKeepsAnOutOfRangeRest() {
        let template = WorkoutTemplate(name: "Mixed", exercises: [
            TemplateExercise(exercise: squat, restDuration: 5000),
            TemplateExercise(exercise: bench, restDuration: -5),
        ])
        let storage = InMemoryTemplateStorage(templates: [template])
        let viewModel = makeViewModel(storage: storage)
        var draft = TemplateDraft(template: template)
        draft.name = "Renamed"

        #expect(viewModel.saveDraft(draft))

        var expected = template
        expected.name = "Renamed"
        #expect(storage.loadTemplates() == [expected])
        #expect(viewModel.templates[0].exercises.map(\.restDuration) == [5000, -5])
    }

    @Test(arguments: ["Leg Day", "LEG  DAY"])
    func changeMayKeepTheTemplatesOwnName(name: String) {
        let viewModel = makeViewModel(storage: InMemoryTemplateStorage(templates: [legDay, pushDay]))
        var draft = TemplateDraft(template: legDay)
        draft.name = name
        draft.removeExercises(atOffsets: [0, 2])

        #expect(viewModel.saveDraft(draft))

        #expect(viewModel.templates[0].exercises == [legDay.exercises[1]])
    }

    /// Either rule failing undoes the other change, as do both failing.
    @Test(arguments: [("push  day", true), ("", true), ("New Name", false), ("", false)])
    func brokenRuleChangesNothing(name: String, hasExercise: Bool) {
        let storage = FailingTemplateStorage(templates: [legDay, pushDay])
        let viewModel = makeViewModel(storage: storage)
        var draft = TemplateDraft(template: legDay)
        draft.name = name
        draft.removeExercises(atOffsets: hasExercise ? [0, 2] : [0, 1, 2])

        #expect(!viewModel.saveDraft(draft))

        #expect(viewModel.changeErrorMessage != nil)
        #expect(storage.saveCallCount == 0)
        #expect(viewModel.templates == [legDay, pushDay])
    }

    @Test func changeIgnoresUnknownID() {
        let storage = FailingTemplateStorage(templates: [legDay])
        let viewModel = makeViewModel(storage: storage)

        let unsaved = WorkoutTemplate(name: "New", exercises: legDay.exercises)

        #expect(!viewModel.saveDraft(TemplateDraft(template: unsaved)))

        #expect(storage.saveCallCount == 0)
        #expect(viewModel.templates == [legDay])
    }

    @Test func templateLoadedEmptyCanBeGivenExercises() {
        let empty = WorkoutTemplate(name: "Empty", exercises: [])
        let viewModel = makeViewModel(storage: InMemoryTemplateStorage(templates: [empty]))
        var draft = TemplateDraft(template: empty)
        draft.addExercise(bench)

        #expect(viewModel.saveDraft(draft))

        #expect(viewModel.templates.map(\.id) == [empty.id])
        #expect(viewModel.templates.map(\.exercises) == [draft.exercises])
    }

    @Test func draftEntryShowsTheCurrentName() {
        let viewModel = makeViewModel(currentVersion: lookupWithRenamedSquat())
        #expect(viewModel.currentExercise(of: TemplateExercise(exercise: squat)) == renamedSquat)
    }

    // MARK: - Deleting

    @Test func deleteRemovesOnlyThatTemplateAndSaves() {
        let storage = InMemoryTemplateStorage(templates: [legDay, pushDay])
        let viewModel = makeViewModel(storage: storage)

        #expect(viewModel.deleteTemplate(id: legDay.id))

        #expect(viewModel.templates == [pushDay])
        #expect(storage.loadTemplates() == [pushDay])
    }

    @Test func deleteIgnoresUnknownID() {
        let storage = FailingTemplateStorage(templates: [legDay])
        let viewModel = makeViewModel(storage: storage)

        #expect(!viewModel.deleteTemplate(id: UUID()))

        #expect(storage.saveCallCount == 0)
        #expect(viewModel.templates == [legDay])
    }

    @Test func deletingLeavesAWorkoutStartedFromItUnchanged() {
        let viewModel = makeViewModel(storage: InMemoryTemplateStorage(templates: [legDay]))
        let workouts = makeWorkoutViewModel()
        workouts.startWorkout(with: viewModel.plannedExercises(in: legDay))
        let workoutsBefore = workouts.workouts

        #expect(viewModel.deleteTemplate(id: legDay.id))

        #expect(workouts.workouts == workoutsBefore)
    }

    // MARK: - Failed saves

    /// A change to the saved templates, so one test can cover them all.
    enum Change: CaseIterable {
        case create, createFromWorkout, change, delete
    }

    /// A draft of "Leg Day" renamed to "New", with only its first exercise.
    func changedLegDay() -> TemplateDraft {
        var draft = TemplateDraft(template: legDay)
        draft.name = "New"
        draft.removeExercises(atOffsets: [1, 2])
        return draft
    }

    /// Creates "New", or changes or deletes "Leg Day". Returns whether it was saved.
    func apply(_ change: Change, to viewModel: TemplateListViewModel) -> Bool {
        switch change {
        case .create: viewModel.saveDraft(newDraft(name: "New", exercises: [bench]))
        case .createFromWorkout: viewModel.createTemplate(name: "New", from: endedWorkout(of: [bench]))
        case .change: viewModel.saveDraft(changedLegDay())
        case .delete: viewModel.deleteTemplate(id: legDay.id)
        }
    }

    @Test(arguments: Change.allCases)
    func failedSaveLeavesTheTemplatesUnchanged(change: Change) {
        let storage = FailingTemplateStorage(templates: [legDay, pushDay], saveFails: true)
        let viewModel = makeViewModel(storage: storage)

        #expect(!apply(change, to: viewModel))

        #expect(storage.saveCallCount == 1)
        #expect(viewModel.templates == [legDay, pushDay])
        #expect(viewModel.changeErrorMessage != nil)
    }

    /// One failed save doesn't turn saving off, and an undone template doesn't hold its name.
    @Test(arguments: Change.allCases)
    func changeWorksAfterFailedSave(change: Change) {
        let storage = FailingTemplateStorage(templates: [legDay, pushDay], saveFails: true)
        let viewModel = makeViewModel(storage: storage)
        #expect(!apply(change, to: viewModel))

        storage.saveFails = false

        #expect(apply(change, to: viewModel))
        #expect(storage.templates == viewModel.templates)
        #expect(storage.templates != [legDay, pushDay])
        #expect(viewModel.changeErrorMessage == nil)
    }

    /// The list shows the old state until the save succeeds.
    @Test(arguments: Change.allCases)
    func changeIsNotShownUntilSaved(change: Change) {
        let storage = FailingTemplateStorage(templates: [legDay, pushDay])
        let viewModel = makeViewModel(storage: storage)
        var templatesDuringSave: [WorkoutTemplate]?
        storage.onSave = { templatesDuringSave = viewModel.templates }

        #expect(apply(change, to: viewModel))

        #expect(templatesDuringSave == [legDay, pushDay])
    }

    @Test func clearChangeErrorRemovesOnlyTheChangeError() {
        let viewModel = makeViewModel(storage: FailingTemplateStorage(loadFails: true))
        #expect(!viewModel.deleteTemplate(id: legDay.id))
        #expect(viewModel.changeErrorMessage != nil)

        viewModel.clearChangeError()

        #expect(viewModel.changeErrorMessage == nil)
        #expect(viewModel.loadErrorMessage != nil)
    }
}
