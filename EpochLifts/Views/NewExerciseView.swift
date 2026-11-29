import SwiftUI
import WorkoutCore

/// The form for creating a custom exercise. Calls `onCreate` once the exercise is saved.
struct NewExerciseView: View {
    var exerciseCatalogue: ExerciseCatalogueViewModel
    let onCreate: (ExerciseType) -> Void

    @State private var name = ""

    var body: some View {
        Form {
            TextField("Name", text: $name)
                .textInputAutocapitalization(.words)
            if let message = exerciseCatalogue.createErrorMessage {
                Text(message)
            }
            Button("Save exercise") {
                if let exercise = exerciseCatalogue.createExercise(name: name) {
                    onCreate(exercise)
                }
            }
        }
        .navigationTitle("New exercise")
        .onAppear {
            exerciseCatalogue.clearCreateError()
        }
    }
}

#Preview {
    NavigationStack {
        NewExerciseView(exerciseCatalogue: ExerciseCatalogueViewModel(storage: InMemoryExerciseStorage())) { _ in }
    }
}
