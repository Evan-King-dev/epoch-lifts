import SwiftUI
import WorkoutCore

/// The user's own exercises, active and archived: tap to rename, swipe an active one to
/// archive it, and restore archived ones. Built-ins aren't listed, since they can't change (ADR-019).
struct CustomExercisesView: View {
    var exerciseCatalogue: ExerciseCatalogueViewModel

    var body: some View {
        List {
            StorageErrorSection(message: exerciseCatalogue.changeErrorMessage)

            Section("Active") {
                if exerciseCatalogue.activeCustomExercises.isEmpty {
                    Text("No active custom exercises.")
                }
                ForEach(exerciseCatalogue.activeCustomExercises) { exercise in
                    NavigationLink(exercise.name) {
                        RenameExerciseView(exerciseCatalogue: exerciseCatalogue, exercise: exercise)
                    }
                    .swipeActions {
                        // No destructive role: it could remove the row even if the save failed.
                        Button("Archive") {
                            exerciseCatalogue.archiveExercise(id: exercise.id)
                        }
                    }
                }
            }

            Section("Archived") {
                if exerciseCatalogue.archivedExercises.isEmpty {
                    Text("No archived exercises.")
                }
                ForEach(exerciseCatalogue.archivedExercises) { exercise in
                    NavigationLink {
                        RenameExerciseView(exerciseCatalogue: exerciseCatalogue, exercise: exercise)
                    } label: {
                        HStack {
                            Text(exercise.name)
                            Spacer()
                            Button("Restore") {
                                exerciseCatalogue.restoreExercise(id: exercise.id)
                            }
                            // Keeps a tap on the button from also opening the row.
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
        }
        .navigationTitle("Custom exercises")
        .onAppear {
            exerciseCatalogue.clearChangeError()
        }
    }
}

#Preview {
    let storage = InMemoryExerciseStorage(customExercises: [
        CustomExercise(exercise: .makeCustom(name: "Hack Squat")),
        CustomExercise(exercise: .makeCustom(name: "Cable Row"), isArchived: true),
    ])
    NavigationStack {
        CustomExercisesView(exerciseCatalogue: ExerciseCatalogueViewModel(storage: storage))
    }
}
