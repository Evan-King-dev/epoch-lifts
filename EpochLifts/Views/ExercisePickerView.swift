import SwiftUI
import WorkoutCore

/// A list of the available exercises, with a row for creating a new one. Calls `onSelect`
/// with the exercise the user taps or creates.
struct ExercisePickerView: View {
    var exerciseCatalogue: ExerciseCatalogueViewModel
    let onSelect: (ExerciseType) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                StorageErrorSection(message: exerciseCatalogue.loadErrorMessage)

                if exerciseCatalogue.canCreateExercises {
                    Section {
                        NavigationLink("New exercise") {
                            NewExerciseView(exerciseCatalogue: exerciseCatalogue, onCreate: onSelect)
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
