import Foundation
import Observation
import os
import WorkoutCore

/// Screen state and actions for workout templates: showing, creating, changing
/// and deleting them (ADR-020).
///
/// Separate from the other ViewModels, so unreadable templates never stop workouts or custom
/// exercises from being saved, or the other way around.
@MainActor
@Observable
final class TemplateListViewModel {

    /// Every template and the rules for changing them. Matches what is on disk, unless the
    /// load failed; then it is empty.
    private var templateList = TemplateList()

    /// All templates, in the user's order. Their exercises are saved copies that can hold
    /// older names; use `plannedExercises(in:)` to show or start one.
    var templates: [WorkoutTemplate] {
        templateList.templates
    }

    /// False after a failed load, so unreadable templates are never overwritten (ADR-008).
    private(set) var canChangeTemplates = true

    /// Shown when the saved templates couldn't be read, saying so if they are from a newer version of the app.
    private(set) var loadErrorMessage: String?

    /// Why the last change wasn't made: it broke a template rule or couldn't be saved.
    private(set) var changeErrorMessage: String?

    private static let cannotReadMessage =
        "Your templates couldn't be read, so they can't be created, changed or deleted. Workouts and exercises still work."
    private static let newerVersionMessage =
        "Your templates are from a newer version of the app. Update the app to see them. They can't be created, changed or deleted. Workouts and exercises still work."
    private static let cannotSaveMessage = "The change couldn't be saved. Try again."

    private let storage: any TemplateStorage
    private let currentVersion: (ExerciseType) -> ExerciseType
    private let logger = Logger(subsystem: "EpochLifts", category: "TemplateListViewModel")

    /// - Parameters:
    ///   - storage: Where templates are loaded from and saved to.
    ///   - currentVersion: Returns the catalogue's current copy of an exercise, or the exercise
    ///     itself if it isn't in the catalogue. A function, so this ViewModel doesn't depend on
    ///     the exercise catalogue's.
    init(storage: any TemplateStorage, currentVersion: @escaping (ExerciseType) -> ExerciseType) {
        self.storage = storage
        self.currentVersion = currentVersion

        do {
            templateList = TemplateList(templates: try storage.loadTemplates())
        } catch {
            logger.error("Loading templates failed: \(String(describing: error), privacy: .public)")
            canChangeTemplates = false
            if case TemplateStorageError.unsupportedFormatVersion = error {
                loadErrorMessage = Self.newerVersionMessage
            } else {
                loadErrorMessage = Self.cannotReadMessage
            }
        }
    }

    /// A template's exercises in order with their current names and each entry's rest, for
    /// showing it or starting a workout from it. The saved copies don't change.
    func plannedExercises(in template: WorkoutTemplate) -> [PlannedExercise] {
        template.exercises.map {
            PlannedExercise(exercise: currentExercise(of: $0), restDuration: $0.restDuration)
        }
    }

    /// An entry's exercise with its current name, for showing a draft that isn't saved yet.
    /// The saved copy doesn't change.
    func currentExercise(of entry: TemplateExercise) -> ExerciseType {
        currentVersion(entry.exercise)
    }

    /// Whether a draft is complete enough to try saving. The other name rules are checked on save.
    func canSave(name: String, exercises: [TemplateExercise]) -> Bool {
        canChangeTemplates && !isNameEmpty(name) && !exercises.isEmpty
    }

    /// Whether a typed name is empty or only spaces.
    func isNameEmpty(_ name: String) -> Bool {
        name.allSatisfy(\.isWhitespace)
    }

    // MARK: - Changing templates

    // Each change is made on a copy of the list that is kept only if the save succeeds, so a
    // failed save leaves nothing to undo.

    /// Creates a template from an ended workout and saves it. Keeps every exercise in order
    /// with its current name and its stored rest, including duplicates and those with no sets.
    /// - Returns: Whether it was created. `false` leaves the templates unchanged: the workout
    ///   is still in progress, a template rule was broken, or it couldn't be saved.
    func createTemplate(name: String, from workout: Workout) -> Bool {
        guard !workout.isActive else { return false }

        // New entries, so no ID is shared with the workout.
        let exercises = workout.exercises.map {
            TemplateExercise(exercise: currentVersion($0.exercise), restDuration: $0.restDuration)
        }
        return createTemplate(name: name, exercises: exercises)
    }

    /// Creates a template from a list of exercises and saves it.
    /// - Returns: Whether it was created. `false` leaves the templates unchanged: a template
    ///   rule was broken, or it couldn't be saved.
    func createTemplate(name: String, exercises: [TemplateExercise]) -> Bool {
        guard checkCanChange() else { return false }

        var changedList = templateList
        do {
            _ = try changedList.create(name: name, exercises: exercises)
        } catch {
            changeErrorMessage = Self.message(for: error)
            return false
        }

        return save(changedList)
    }

    /// Changes a template's name and exercises in one save.
    /// - Parameter exercises: The template's own entries, reordered or removed, plus any new
    ///   ones. Stored exactly as given, so kept entries keep their IDs, copies and rest.
    /// - Returns: Whether both were changed. `false` leaves the templates unchanged: a template
    ///   rule was broken, the change couldn't be saved, or no template has this ID.
    func changeTemplate(id: UUID, name: String, exercises: [TemplateExercise]) -> Bool {
        guard checkCanChange() else { return false }

        var changedList = templateList
        do {
            guard try changedList.rename(id: id, to: name),
                  try changedList.changeExercises(id: id, to: exercises)
            else { return false }
        } catch {
            changeErrorMessage = Self.message(for: error)
            return false
        }

        return save(changedList)
    }

    /// Deletes a template permanently and saves that. Workouts started from it are unaffected.
    /// - Returns: Whether it was deleted. `false` leaves the templates unchanged: the change
    ///   couldn't be saved, or no template has this ID.
    @discardableResult
    func deleteTemplate(id: UUID) -> Bool {
        guard checkCanChange() else { return false }

        var changedList = templateList
        guard changedList.delete(id: id) else { return false }
        return save(changedList)
    }

    /// Removes an earlier `changeErrorMessage`, for when a screen that shows it is opened or
    /// the typed name changes.
    func clearChangeError() {
        changeErrorMessage = nil
    }

    // MARK: - Private

    /// Whether changes can be saved. Shows why not after a failed load.
    private func checkCanChange() -> Bool {
        if !canChangeTemplates {
            changeErrorMessage = loadErrorMessage
        }
        return canChangeTemplates
    }

    /// Saves a changed copy of the list, and keeps it only if the save succeeds.
    /// - Returns: Whether it was saved.
    private func save(_ changedList: TemplateList) -> Bool {
        do {
            try storage.saveTemplates(changedList.templates)
        } catch {
            logger.error("Saving templates failed: \(String(describing: error), privacy: .public)")
            changeErrorMessage = Self.cannotSaveMessage
            return false
        }

        templateList = changedList
        clearChangeError()
        return true
    }

    private static func message(for error: TemplateError) -> String {
        switch error {
        case .emptyName: "Enter a name."
        case .nameAlreadyUsed: "A template with that name already exists."
        case .noExercises: "A template needs at least one exercise."
        }
    }
}
