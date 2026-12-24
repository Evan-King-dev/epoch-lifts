import SwiftUI
import WorkoutCore

/// The Watch app's first screen: the built-in exercises, each opening `SetView`.
///
/// Shows only `ExerciseType.defaults`. Custom exercises are stored on the phone and are
/// not shown until the phone and Watch exchange data (ADR-015).
struct ExerciseListView: View {
    var recorder: SetRecorder

    var body: some View {
        NavigationStack {
            List(ExerciseType.defaults) { exercise in
                NavigationLink(exercise.name, value: exercise)
            }
            .navigationTitle("Exercises")
            .navigationDestination(for: ExerciseType.self) { exercise in
                SetView(exercise: exercise, recorder: recorder)
            }
        }
    }
}

#Preview {
    ExerciseListView(
        recorder: SetRecorder(recordingFolder: WatchRecordingFolder(folder: .temporaryDirectory))
    )
}
