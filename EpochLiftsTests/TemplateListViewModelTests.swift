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

    @Test func currentExercisesUseTheLookupInOrderAndKeepDuplicates() {
        let storage = FailingTemplateStorage(templates: [legDay])
        let viewModel = makeViewModel(storage: storage, currentVersion: lookupWithRenamedSquat())

        #expect(viewModel.currentExercises(in: legDay) == [renamedSquat, bench, renamedSquat])

        #expect(viewModel.templates == [legDay])
        #expect(storage.saveCallCount == 0)
    }

    @Test func templateWithNoExercisesHasNoCurrentExercises() {
        let empty = WorkoutTemplate(name: "Empty", exercises: [])
        let viewModel = makeViewModel(storage: InMemoryTemplateStorage(templates: [empty]))
        #expect(viewModel.templates == [empty])
        #expect(viewModel.currentExercises(in: empty).isEmpty)
    }

    /// The real lookup: a rename changes what is shown, never the saved copy, and archiving
    /// changes nothing.
    @Test func renamingAndArchivingInTheCatalogue() {
        let catalogue = ExerciseCatalogueViewModel(
            storage: InMemoryExerciseStorage(customExercises: [CustomExercise(exercise: squat)])
        )
        let storage = InMemoryTemplateStorage(templates: [legDay])
        let viewModel = makeViewModel(storage: storage) { catalogue.currentVersion(of: $0) }
        #expect(viewModel.currentExercises(in: legDay) == [squat, bench, squat])

        #expect(catalogue.renameExercise(id: squat.id, to: renamedSquat.name))
        #expect(catalogue.archiveExercise(id: squat.id))

        #expect(viewModel.currentExercises(in: legDay) == [renamedSquat, bench, renamedSquat])
        #expect(storage.loadTemplates() == [legDay])
    }

    // MARK: - Starting

    @Test func startingUsesCurrentNamesAndNewIDs() throws {
        let viewModel = makeViewModel(
            storage: InMemoryTemplateStorage(templates: [legDay]),
            currentVersion: lookupWithRenamedSquat()
        )
        let workouts = makeWorkoutViewModel()

        workouts.startWorkout(with: viewModel.currentExercises(in: legDay))

        let exercises = try #require(workouts.activeWorkout).exercises
        #expect(exercises.map(\.exercise) == [renamedSquat, bench, renamedSquat])
        #expect(Set(exercises.map(\.id)).isDisjoint(with: legDay.exercises.map(\.id)))
        #expect(viewModel.templates == [legDay])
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
        #expect(created.exercises.allSatisfy { $0.restDuration == nil })
        #expect(storage.loadTemplates() == viewModel.templates)
        #expect(viewModel.changeErrorMessage == nil)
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
        workouts.startWorkout(with: viewModel.currentExercises(in: legDay))
        let workoutsBefore = workouts.workouts

        #expect(viewModel.deleteTemplate(id: legDay.id))

        #expect(workouts.workouts == workoutsBefore)
    }

    // MARK: - Failed saves

    /// A change to the saved templates, so one test can cover both.
    enum Change: CaseIterable {
        case create, delete
    }

    /// Creates "New" or deletes "Leg Day". Returns whether it was saved.
    func apply(_ change: Change, to viewModel: TemplateListViewModel) -> Bool {
        switch change {
        case .create: viewModel.createTemplate(name: "New", from: endedWorkout(of: [bench]))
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
