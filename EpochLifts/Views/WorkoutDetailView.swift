import SwiftUI
import WorkoutCore

/// A past workout: its date, duration, and each exercise's sets, with swipe to delete, and
/// saving it as a template.
/// Looks the workout up by ID so it always shows the latest data, and closes itself if the
/// workout is deleted (for example, when its last set is removed).
struct WorkoutDetailView: View {
    var viewModel: WorkoutViewModel
    var templateList: TemplateListViewModel
    let workoutID: UUID

    @State private var isShowingSaveAsTemplate = false
    @State private var isConfirmingDeleteExercise = false
    @State private var exerciseToDelete: LoggedExercise?
    @Environment(\.dismiss) private var dismiss

    private var workout: Workout? {
        viewModel.workout(id: workoutID)
    }

    var body: some View {
        List {
            StorageErrorSection(message: viewModel.storageErrorMessage)

            if let workout {
                Section {
                    LabeledContent("Date", value: workoutDateText(workout.startedAt))
                    LabeledContent("Duration", value: elapsedTimeText(workout.duration()))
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

                        LoggedSetRows(viewModel: viewModel, exercise: exercise)
                    }
                }

                if templateList.canChangeTemplates {
                    Section {
                        Button("Save as template") {
                            isShowingSaveAsTemplate = true
                        }
                    }
                }
            }
        }
        .navigationTitle("Workout")
        .onChange(of: workout == nil) { _, isDeleted in
            if isDeleted {
                dismiss()
            }
        }
        .sheet(isPresented: $isShowingSaveAsTemplate) {
            if let workout {
                SaveAsTemplateView(templateList: templateList, workout: workout)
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
}

#Preview {
    let past = Workout(
        startedAt: .now.addingTimeInterval(-3_600),
        endedAt: .now,
        exercises: [
            LoggedExercise(
                exercise: ExerciseType.defaults[0],
                sets: [
                    LoggedSet(reps: 8, weightLb: 135, completedAt: .now, repSource: .manual),
                    LoggedSet(reps: 6, weightLb: 145, completedAt: .now, repSource: .manual),
                ]
            )
        ]
    )
    let storage = InMemoryWorkoutStorage(workouts: [past])
    NavigationStack {
        WorkoutDetailView(
            viewModel: WorkoutViewModel(storage: storage, repCounter: ManualRepCounter(), restAlert: SilentRestAlert()),
            templateList: TemplateListViewModel(storage: InMemoryTemplateStorage(), currentVersion: { $0 }),
            workoutID: past.id
        )
    }
}
