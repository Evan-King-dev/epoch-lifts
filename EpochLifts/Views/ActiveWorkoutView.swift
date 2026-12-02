import SwiftUI
import WorkoutCore

/// The workout in progress: its exercises and sets, logging new sets, adding exercises
/// and ending the workout.
struct ActiveWorkoutView: View {
    var viewModel: WorkoutViewModel
    var exerciseCatalogue: ExerciseCatalogueViewModel

    @State private var isShowingExercisePicker = false
    @State private var isConfirmingEndWorkout = false
    @State private var isConfirmingDeleteExercise = false
    @State private var exerciseToDelete: LoggedExercise?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            StorageErrorSection(message: viewModel.storageErrorMessage)

            if let workout = viewModel.activeWorkout {
                Section {
                    WorkoutTimerView(workout: workout)
                    RestTimerView(viewModel: viewModel)
                }

                ForEach(workout.exercises) { exercise in
                    Section {
                        NavigationLink(exercise.exercise.name) {
                            ExerciseHistoryView(
                                viewModel: viewModel,
                                exerciseTypeID: exercise.exercise.id,
                                exerciseName: exercise.exercise.name
                            )
                        }
                        .swipeActions {
                            // No destructive role: it could remove the row before the delete is confirmed.
                            Button("Delete") {
                                exerciseToDelete = exercise
                                isConfirmingDeleteExercise = true
                            }
                        }

                        if let lastSession = viewModel.exerciseHistory(forTypeID: exercise.exercise.id).lastSession {
                            Text("Last time: \(lastTimeText(lastSession))")
                        }

                        LabeledContent("Rest", value: plannedRestText(for: exercise))

                        LoggedSetRows(viewModel: viewModel, exercise: exercise)

                        LogSetView(viewModel: viewModel, exerciseID: exercise.id)
                    }
                }

                Section {
                    Button("Add exercise") {
                        isShowingExercisePicker = true
                    }
                    Button("End workout", role: .destructive) {
                        isConfirmingEndWorkout = true
                    }
                }
            } else {
                Text("No workout in progress.")
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Workout")
        .sheet(isPresented: $isShowingExercisePicker) {
            ExercisePickerView(exerciseCatalogue: exerciseCatalogue) { exerciseType in
                viewModel.addExercise(exerciseType)
                isShowingExercisePicker = false
            }
        }
        .confirmationDialog("End this workout?", isPresented: $isConfirmingEndWorkout, titleVisibility: .visible) {
            Button("End workout", role: .destructive) {
                viewModel.endWorkout()
                dismiss()
            }
        } message: {
            if viewModel.isActiveWorkoutEmpty {
                Text("This workout has no sets, so it won't be saved.")
            } else if viewModel.isSetInProgress {
                Text("The set in progress hasn't been saved and will be discarded.")
            }
        }
        .confirmationDialog(
            "Delete this exercise?",
            isPresented: $isConfirmingDeleteExercise,
            titleVisibility: .visible,
            presenting: exerciseToDelete
        ) { exercise in
            Button("Delete \(exercise.exercise.name)", role: .destructive) {
                viewModel.deleteExercise(id: exercise.id)
            }
        } message: { _ in
            Text("Its sets will be deleted too.")
        }
    }

    /// The rest that follows a set of this exercise, marked when it is the global one (ADR-018).
    private func plannedRestText(for exercise: LoggedExercise) -> String {
        let text = restTimeText(viewModel.restDuration(for: exercise))
        return exercise.restDuration == nil ? "\(text) (default)" : text
    }

    /// A session's sets on one line, e.g. "135 × 8, 135 × 7", with 0 lb shown as bodyweight.
    private func lastTimeText(_ session: ExerciseSession) -> String {
        session.sets
            .map { set in
                let weight = set.weightLb == 0 ? "Bodyweight" : SetInput.text(forWeightLb: set.weightLb)
                return "\(weight) × \(set.reps)"
            }
            .joined(separator: ", ")
    }
}

#Preview {
    let bench = LoggedExercise(
        exercise: ExerciseType.defaults[0],
        sets: [
            LoggedSet(reps: 8, weightLb: 135, completedAt: .now, repSource: .manual),
            LoggedSet(reps: 6, weightLb: 145, completedAt: .now, repSource: .manual),
        ]
    )
    let past = Workout(
        startedAt: .now.addingTimeInterval(-86_400),
        endedAt: .now.addingTimeInterval(-82_800),
        exercises: [
            LoggedExercise(exercise: ExerciseType.defaults[0], sets: [
                LoggedSet(reps: 8, weightLb: 135, completedAt: .now.addingTimeInterval(-86_000), repSource: .manual),
                LoggedSet(reps: 7, weightLb: 135, completedAt: .now.addingTimeInterval(-85_800), repSource: .manual),
            ])
        ]
    )
    let storage = InMemoryWorkoutStorage(workouts: [past, Workout(startedAt: .now, exercises: [bench])])
    NavigationStack {
        ActiveWorkoutView(
            viewModel: WorkoutViewModel(storage: storage, repCounter: ManualRepCounter(), restAlert: SilentRestAlert()),
            exerciseCatalogue: ExerciseCatalogueViewModel(storage: InMemoryExerciseStorage())
        )
    }
}
