import SwiftUI
import WorkoutCore

/// The start screen: start or resume a workout, start one from a template, and browse and
/// delete templates and past workouts.
struct WorkoutListView: View {
    var viewModel: WorkoutViewModel
    var exerciseCatalogue: ExerciseCatalogueViewModel
    var templateList: TemplateListViewModel

    @State private var isShowingActiveWorkout = false
    @State private var isConfirmingDeleteTemplate = false
    @State private var templateToDelete: WorkoutTemplate?

    var body: some View {
        NavigationStack {
            List {
                StorageErrorSection(message: viewModel.storageErrorMessage)

                Section {
                    if viewModel.canStartWorkout {
                        Button("Start workout") {
                            viewModel.startWorkout()
                            isShowingActiveWorkout = true
                        }
                    } else {
                        Button("Resume workout") {
                            isShowingActiveWorkout = true
                        }
                    }
                }

                Section("Templates") {
                    if let message = templateList.loadErrorMessage {
                        Text(message)
                    } else if templateList.templates.isEmpty {
                        Text("No templates yet. Save one from a past workout.")
                    }
                    if let message = templateList.changeErrorMessage {
                        Text(message)
                    }
                    ForEach(templateList.templates) { template in
                        templateRow(template)
                    }
                }

                Section("History") {
                    if viewModel.pastWorkouts.isEmpty {
                        Text("No past workouts yet.")
                    }
                    ForEach(viewModel.pastWorkouts) { workout in
                        NavigationLink {
                            WorkoutDetailView(
                                viewModel: viewModel,
                                templateList: templateList,
                                workoutID: workout.id
                            )
                        } label: {
                            VStack(alignment: .leading) {
                                Text(workoutDateText(workout.startedAt))
                                Text("\(elapsedTimeText(workout.duration())) · Exercises: \(workout.exercises.count) · Sets: \(workout.totalSets)")
                            }
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) {
                                viewModel.deleteWorkout(id: workout.id)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Workouts")
            .onAppear {
                templateList.clearChangeError()
            }
            .confirmationDialog(
                "Delete this template?",
                isPresented: $isConfirmingDeleteTemplate,
                titleVisibility: .visible,
                presenting: templateToDelete
            ) { template in
                Button("Delete \(template.name)", role: .destructive) {
                    templateList.deleteTemplate(id: template.id)
                }
            } message: { _ in
                Text("This can't be undone. Your workouts aren't affected.")
            }
            .navigationDestination(isPresented: $isShowingActiveWorkout) {
                ActiveWorkoutView(viewModel: viewModel, exerciseCatalogue: exerciseCatalogue)
            }
        }
        .sheet(item: editingSetBinding) { _ in
            EditSetView(viewModel: viewModel)
        }
    }

    /// A template's name and its exercises' current names, with a button to start a workout
    /// from it and swipe to delete.
    private func templateRow(_ template: WorkoutTemplate) -> some View {
        let exercises = templateList.currentExercises(in: template)
        return HStack {
            VStack(alignment: .leading) {
                Text(template.name)
                Text(exercises.isEmpty ? "No exercises" : exercises.map(\.name).joined(separator: ", "))
            }
            Spacer()
            Button("Start") {
                viewModel.startWorkout(with: exercises)
                isShowingActiveWorkout = true
            }
            // Keeps a tap elsewhere on the row from starting the workout.
            .buttonStyle(.borderless)
            .disabled(!viewModel.canStartWorkout)
        }
        .swipeActions {
            // No destructive role: it could remove the row before the delete is confirmed.
            Button("Delete") {
                templateToDelete = template
                isConfirmingDeleteTemplate = true
            }
        }
    }

    /// Shows the edit sheet while an edit is open on a set that still exists, from any
    /// screen in the stack. Swiping the sheet away cancels the edit.
    private var editingSetBinding: Binding<LoggedSet?> {
        Binding(
            get: { viewModel.editingSet },
            set: { newValue in
                if newValue == nil {
                    viewModel.cancelEdit()
                }
            }
        )
    }
}

#Preview("With history and a template") {
    let pastWorkout = Workout(
        startedAt: .now.addingTimeInterval(-86_400),
        endedAt: .now.addingTimeInterval(-82_800),
        exercises: [
            LoggedExercise(
                exercise: ExerciseType.defaults[0],
                sets: [LoggedSet(reps: 8, weightLb: 135, completedAt: .now, repSource: .manual)]
            )
        ]
    )
    let template = WorkoutTemplate(
        name: "Push day",
        exercises: [TemplateExercise(exercise: ExerciseType.defaults[0])]
    )
    let storage = InMemoryWorkoutStorage(workouts: [pastWorkout])
    WorkoutListView(
        viewModel: WorkoutViewModel(storage: storage, repCounter: ManualRepCounter(), restAlert: SilentRestAlert()),
        exerciseCatalogue: ExerciseCatalogueViewModel(storage: InMemoryExerciseStorage()),
        templateList: TemplateListViewModel(storage: InMemoryTemplateStorage(templates: [template]), currentVersion: { $0 })
    )
}

#Preview("Workout in progress") {
    let storage = InMemoryWorkoutStorage(workouts: [Workout(startedAt: .now)])
    WorkoutListView(
        viewModel: WorkoutViewModel(storage: storage, repCounter: ManualRepCounter(), restAlert: SilentRestAlert()),
        exerciseCatalogue: ExerciseCatalogueViewModel(storage: InMemoryExerciseStorage()),
        templateList: TemplateListViewModel(storage: InMemoryTemplateStorage(), currentVersion: { $0 })
    )
}
