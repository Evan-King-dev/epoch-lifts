import SwiftUI
import WorkoutCore

/// A list of the available exercises, with rows for creating a new one and changing the custom
/// ones. Calls `onSelect` with the exercise the user taps, creates, or restores while creating.
struct ExercisePickerView: View {
    var exerciseCatalogue: ExerciseCatalogueViewModel
    let onSelect: (ExerciseType) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                StorageErrorSection(message: exerciseCatalogue.loadErrorMessage)

                if exerciseCatalogue.canChangeExercises {
                    Section {
                        NavigationLink("New exercise") {
                            NewExerciseView(exerciseCatalogue: exerciseCatalogue, onCreate: onSelect)
                        }
                        NavigationLink("Custom exercises") {
                            CustomExercisesView(exerciseCatalogue: exerciseCatalogue)
                        }
                    }
                }

                Section {
                    ForEach(exerciseCatalogue.availableExercises) { exerciseType in
                        Button(exerciseType.name) {
                            onSelect(exerciseType)
                        }
                    }
                }
            }
            .navigationTitle("Add exercise")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
    }
}

#Preview {
    ExercisePickerView(exerciseCatalogue: ExerciseCatalogueViewModel(storage: InMemoryExerciseStorage())) { _ in }
}
