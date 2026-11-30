import SwiftUI
import WorkoutCore

/// The form for renaming a custom exercise, archived or not. Closes once the new name is saved.
struct RenameExerciseView: View {
    var exerciseCatalogue: ExerciseCatalogueViewModel
    let exercise: ExerciseType

    @State private var name: String
    @Environment(\.dismiss) private var dismiss

    init(exerciseCatalogue: ExerciseCatalogueViewModel, exercise: ExerciseType) {
        self.exerciseCatalogue = exerciseCatalogue
        self.exercise = exercise
        _name = State(initialValue: exercise.name)
    }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name)
                    .textInputAutocapitalization(.words)
                if let message = exerciseCatalogue.changeErrorMessage {
                    Text(message)
                }
                Button("Save name") {
                    if exerciseCatalogue.renameExercise(id: exercise.id, to: name) {
                        dismiss()
                    }
                }
            } footer: {
                Text("Workouts that already use this exercise keep the old name.")
            }
        }
        .navigationTitle("Rename exercise")
        .onAppear {
            exerciseCatalogue.clearChangeError()
        }
        .onChange(of: name) {
            exerciseCatalogue.clearChangeError()
        }
    }
}

#Preview {
    let exercise = ExerciseType.makeCustom(name: "Hack Squat")
    let storage = InMemoryExerciseStorage(customExercises: [CustomExercise(exercise: exercise)])
    NavigationStack {
        RenameExerciseView(exerciseCatalogue: ExerciseCatalogueViewModel(storage: storage), exercise: exercise)
    }
}
