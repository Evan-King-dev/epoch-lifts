import Foundation
import Observation
import os
import WorkoutCore

/// Screen state and actions for choosing and creating exercises (ADR-019).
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

    /// False after a failed load, so unreadable custom exercises are never overwritten (ADR-008).
    private(set) var canCreateExercises = true

    /// Shown when the saved custom exercises couldn't be read.
    private(set) var loadErrorMessage: String?

    /// Why the last exercise wasn't created: its name was invalid or it couldn't be saved.
    private(set) var createErrorMessage: String?

    private static let cannotReadMessage =
        "Your custom exercises couldn't be read, so new ones can't be created. Built-in exercises still work."
    private static let cannotSaveMessage = "The exercise couldn't be saved. Try again."

    private let storage: any ExerciseStorage
    private let logger = Logger(subsystem: "EpochLifts", category: "ExerciseCatalogueViewModel")

    /// - Parameter storage: Where custom exercises are loaded from and saved to.
    init(storage: any ExerciseStorage) {
        self.storage = storage

        do {
            catalogue = ExerciseCatalogue(customExercises: try storage.loadCustomExercises())
        } catch {
            logger.error("Loading custom exercises failed: \(String(describing: error), privacy: .public)")
            canCreateExercises = false
            loadErrorMessage = Self.cannotReadMessage
        }
    }

    /// Creates a custom exercise and saves it. The change is made on a copy of the catalogue
    /// that is kept only if the save succeeds, so a failed save leaves nothing to undo.
    /// - Returns: The saved exercise, or `nil`, changing nothing but `createErrorMessage`, if
    ///   the name is invalid or the exercise couldn't be saved.
    func createExercise(name: String) -> ExerciseType? {
        guard canCreateExercises else {
            createErrorMessage = Self.cannotReadMessage
            return nil
        }

        var changedCatalogue = catalogue
        let exercise: ExerciseType
        do {
            exercise = try changedCatalogue.create(name: name)
        } catch {
            createErrorMessage = Self.message(for: error)
            return nil
        }

        do {
            try storage.saveCustomExercises(changedCatalogue.customExercises)
        } catch {
            logger.error("Saving custom exercises failed: \(String(describing: error), privacy: .public)")
            createErrorMessage = Self.cannotSaveMessage
            return nil
        }

        catalogue = changedCatalogue
        createErrorMessage = nil
        return exercise
    }

    /// Removes an earlier `createErrorMessage`, for when the new exercise screen is opened again.
    func clearCreateError() {
        createErrorMessage = nil
    }

    private static func message(for error: ExerciseNameError) -> String {
        switch error {
        case .empty: "Enter a name."
        case .alreadyUsed: "An exercise with that name already exists."
        case .usedByArchived: "An archived exercise has that name."
        }
    }
}
