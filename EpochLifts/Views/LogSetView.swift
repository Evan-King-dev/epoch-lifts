import SwiftUI
import WorkoutCore

/// The rows for logging a set of one exercise: add a set, then check weight and reps and save.
/// Sensor counters also show Finish while counting (ADR-011). Shows nothing while another exercise's set is in progress.
struct LogSetView: View {
    @Bindable var viewModel: WorkoutViewModel
    let exerciseID: UUID

    var body: some View {
        switch viewModel.setPhase {
        case .notStarted:
            Button("Add set") {
                viewModel.beginSet(for: exerciseID)
            }

        case .lifting(let id) where id == exerciseID:
            Button("Finish set") {
                viewModel.finishSet()
            }
            Button("Cancel set") {
                viewModel.cancelSet()
            }

        case .enteringReps(let id) where id == exerciseID:
            SetFormRows(
                draft: $viewModel.setDraft,
                saveTitle: "Save set",
                cancelTitle: "Cancel set",
                onSave: { viewModel.completeSet() },
                onCancel: { viewModel.cancelSet() }
            )

        default:
            EmptyView()
        }
    }
}

#Preview {
    let bench = LoggedExercise(exercise: ExerciseType.defaults[0])
    let storage = InMemoryWorkoutStorage(workouts: [Workout(startedAt: .now, exercises: [bench])])
    List {
        LogSetView(
            viewModel: WorkoutViewModel(storage: storage, repCounter: ManualRepCounter(), restAlert: SilentRestAlert()),
            exerciseID: bench.id
        )
    }
}
