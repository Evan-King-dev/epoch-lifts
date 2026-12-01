import Foundation
import Observation
import os
import WorkoutCore

/// Screen state and actions for choosing exercises and changing the custom ones (ADR-019).
///
/// Separate from `WorkoutViewModel`, so unreadable custom exercises never stop workouts
/// from being saved, or the other way around.
@MainActor
@Observable
final class ExerciseCatalogueViewModel {

    /// Every exercise and the rules for changing the custom ones. Matches what is on disk,
    /// unless the load failed; then it holds only the built-ins.
    private var catalogue = ExerciseCatalogue()

    /// Exercises to offer in the picker: built-ins, then custom exercises that aren't archived.
    var availableExercises: [ExerciseType] {
        catalogue.availableExercises
    }

    /// Custom exercises that aren't archived.
    var activeCustomExercises: [ExerciseType] {
        catalogue.activeCustomExercises
    }

    /// Custom exercises hidden from the picker.
    var archivedExercises: [ExerciseType] {
        catalogue.archivedExercises
    }

    /// The catalogue's own copy of an exercise, with its current name, archived or not. Returns
    /// `exercise` itself if its ID isn't in the catalogue (ADR-020).
    func currentVersion(of exercise: ExerciseType) -> ExerciseType {
        catalogue.currentVersion(of: exercise)
    }

    /// False after a failed load, so unreadable custom exercises are never overwritten (ADR-008).
    private(set) var canChangeExercises = true

    /// Shown when the saved custom exercises couldn't be read, saying so if they are from a newer version of the app.
    private(set) var loadErrorMessage: String?

    /// Why the last change wasn't made: the name was invalid or the change couldn't be saved.
    private(set) var changeErrorMessage: String?

    /// The archived exercise that has the name the user tried to create, to offer restoring it.
    private(set) var exerciseToRestore: ExerciseType?

    private static let cannotReadMessage =
        "Your custom exercises couldn't be read, so they can't be created or changed. Built-in exercises still work."
    private static let newerVersionMessage =
        "Your custom exercises are from a newer version of the app. Update the app to see them. They can't be created or changed. Built-in exercises still work."
    private static let cannotSaveMessage = "The change couldn't be saved. Try again."

    private let storage: any ExerciseStorage
    private let logger = Logger(subsystem: "EpochLifts", category: "ExerciseCatalogueViewModel")

    /// - Parameter storage: Where custom exercises are loaded from and saved to.
    init(storage: any ExerciseStorage) {
        self.storage = storage

        do {
            catalogue = ExerciseCatalogue(customExercises: try storage.loadCustomExercises())
        } catch {
            logger.error("Loading custom exercises failed: \(String(describing: error), privacy: .public)")
            canChangeExercises = false
            if case ExerciseStorageError.unsupportedFormatVersion = error {
                loadErrorMessage = Self.newerVersionMessage
            } else {
                loadErrorMessage = Self.cannotReadMessage
            }
        }
    }

    // MARK: - Changing custom exercises

    // Each change is made on a copy of the catalogue that is kept only if the save succeeds,
    // so a failed save leaves nothing to undo.

    /// Creates a custom exercise and saves it. If an archived exercise has the name,
    /// `exerciseToRestore` is set to it.
    /// - Returns: The saved exercise, or `nil`, leaving the catalogue unchanged, if the name is
    ///   invalid or the exercise couldn't be saved.
    func createExercise(name: String) -> ExerciseType? {
        guard checkCanChange() else { return nil }
        exerciseToRestore = nil

        var changedCatalogue = catalogue
        let exercise: ExerciseType
        do {
            exercise = try changedCatalogue.create(name: name)
        } catch {
            changeErrorMessage = Self.message(for: error)
            if case .usedByArchived(let archived) = error {
                exerciseToRestore = archived
            }
            return nil
        }

        return save(changedCatalogue) ? exercise : nil
    }

    /// Renames a custom exercise, archived or not, and saves it. Workouts keep the old name.
    /// - Returns: Whether it was renamed. `false` leaves the catalogue unchanged: the name is
    ///   invalid, the change couldn't be saved, or no custom exercise has this ID.
    func renameExercise(id: String, to name: String) -> Bool {
        guard checkCanChange() else { return false }

        var changedCatalogue = catalogue
        do {
            guard try changedCatalogue.rename(id: id, to: name) else { return false }
        } catch {
            changeErrorMessage = Self.message(for: error)
            return false
        }

        return save(changedCatalogue)
    }

    /// Hides a custom exercise from the picker and saves that. Workouts that use it are unaffected.
    /// - Returns: Whether it was archived. `false` leaves the catalogue unchanged: the change
    ///   couldn't be saved, or no custom exercise with this ID can be archived.
    @discardableResult
    func archiveExercise(id: String) -> Bool {
        guard checkCanChange() else { return false }

        var changedCatalogue = catalogue
        guard changedCatalogue.archive(id: id) else { return false }
        return save(changedCatalogue)
    }

    /// Shows an archived exercise in the picker again and saves that. Its name is never checked.
    /// - Returns: The restored exercise, or `nil`, leaving the catalogue unchanged, if the change
    ///   couldn't be saved or no archived exercise has this ID.
    @discardableResult
    func restoreExercise(id: String) -> ExerciseType? {
        guard checkCanChange() else { return nil }

        var changedCatalogue = catalogue
        guard changedCatalogue.restore(id: id), save(changedCatalogue) else { return nil }
        return catalogue.activeCustomExercises.first { $0.id == id }
    }

    /// Removes an earlier `changeErrorMessage` and `exerciseToRestore`, for when a screen that
    /// shows them is opened or the typed name changes.
    func clearChangeError() {
        changeErrorMessage = nil
        exerciseToRestore = nil
    }

    // MARK: - Private

    /// Whether changes can be saved. Shows why not after a failed load.
    private func checkCanChange() -> Bool {
        if !canChangeExercises {
            changeErrorMessage = loadErrorMessage
        }
        return canChangeExercises
    }

    /// Saves a changed copy of the catalogue, and keeps it only if the save succeeds.
    /// - Returns: Whether it was saved.
    private func save(_ changedCatalogue: ExerciseCatalogue) -> Bool {
        do {
            try storage.saveCustomExercises(changedCatalogue.customExercises)
        } catch {
            logger.error("Saving custom exercises failed: \(String(describing: error), privacy: .public)")
            changeErrorMessage = Self.cannotSaveMessage
            return false
        }

        catalogue = changedCatalogue
        clearChangeError()
        return true
    }

    private static func message(for error: ExerciseNameError) -> String {
        switch error {
        case .empty: "Enter a name."
        case .alreadyUsed: "An exercise with that name already exists."
        case .usedByArchived: "An archived exercise has that name."
        }
    }
}
