import SwiftUI
import WorkoutCore

/// Read-only history of one exercise type: its personal records, then one section per
/// workout it was done in, newest first. Reads from the ViewModel on every update, so it
/// reflects edits and deletes made elsewhere.
struct ExerciseHistoryView: View {
    var viewModel: WorkoutViewModel
    let exerciseTypeID: String
    let exerciseName: String

    private var history: ExerciseHistory {
        viewModel.exerciseHistory(forTypeID: exerciseTypeID)
    }

    var body: some View {
        let history = history
        List {
            if history.sessions.isEmpty {
                Text("No sets yet.")
            }

            if history.heaviestSet != nil || history.mostRepsSet != nil {
                Section("Personal records") {
                    if let record = history.heaviestSet {
                        LabeledContent("Heaviest", value: recordText(record))
                    }
                    if let record = history.mostRepsSet {
                        LabeledContent("Most reps", value: recordText(record))
                    }
                }
            }

            ForEach(history.sessions, id: \.workoutID) { session in
                Section(workoutDateText(session.workoutStartedAt)) {
                    if session.isActive {
                        Text("In progress")
                    }
                    ForEach(Array(session.sets.enumerated()), id: \.element.id) { index, set in
                        Text("Set \(index + 1): \(setText(set))")
                    }
                }
            }
        }
        .navigationTitle(exerciseName)
    }

    /// A set as weight × reps, with 0 lb shown as bodyweight.
    private func setText(_ set: LoggedSet) -> String {
        let weight = set.weightLb == 0 ? "Bodyweight" : "\(SetInput.text(forWeightLb: set.weightLb)) lb"
        return "\(weight) × \(set.reps)"
    }

    /// A record's set followed by the date of its workout.
    private func recordText(_ record: PersonalRecord) -> String {
        "\(setText(record.set)), \(workoutDateText(record.workoutStartedAt))"
    }
}

#Preview {
    let bench = ExerciseType.defaults[0]
    let past = Workout(
        startedAt: .now.addingTimeInterval(-86_400),
        endedAt: .now.addingTimeInterval(-82_800),
        exercises: [
            LoggedExercise(exercise: bench, sets: [
                LoggedSet(reps: 8, weightLb: 135, completedAt: .now.addingTimeInterval(-86_000), repSource: .manual),
                LoggedSet(reps: 5, weightLb: 185, completedAt: .now.addingTimeInterval(-85_800), repSource: .manual),
            ])
        ]
    )
    let active = Workout(startedAt: .now, exercises: [
        LoggedExercise(exercise: bench, sets: [
            LoggedSet(reps: 12, weightLb: 0, completedAt: .now, repSource: .manual),
        ])
    ])
    let storage = InMemoryWorkoutStorage(workouts: [past, active])
    NavigationStack {
        ExerciseHistoryView(
            viewModel: WorkoutViewModel(storage: storage, repCounter: ManualRepCounter(), restAlert: SilentRestAlert()),
            exerciseTypeID: bench.id,
            exerciseName: bench.name
        )
    }
}
