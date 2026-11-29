import SwiftUI
import WorkoutCore

/// The form for creating a custom exercise, or restoring an archived one with the typed name.
/// Calls `onCreate` once the exercise is saved.
struct NewExerciseView: View {
    var exerciseCatalogue: ExerciseCatalogueViewModel
    let onCreate: (ExerciseType) -> Void

    @State private var name = ""

    var body: some View {
        Form {
            TextField("Name", text: $name)
                .textInputAutocapitalization(.words)
            if let message = exerciseCatalogue.changeErrorMessage {
                Text(message)
            }
            if let archived = exerciseCatalogue.exerciseToRestore {
                Button("Restore and add") {
                    if let exercise = exerciseCatalogue.restoreExercise(id: archived.id) {
                        onCreate(exercise)
                    }
                }
            }
            Button("Save exercise") {
                if let exercise = exerciseCatalogue.createExercise(name: name) {
                    onCreate(exercise)
                }
            }
        }
        .navigationTitle("New exercise")
        .onAppear {
            exerciseCatalogue.clearChangeError()
        }
        .onChange(of: name) {
            exerciseCatalogue.clearChangeError()
        }
    }
}

#Preview {
    NavigationStack {
        NewExerciseView(exerciseCatalogue: ExerciseCatalogueViewModel(storage: InMemoryExerciseStorage())) { _ in }
    }
}
