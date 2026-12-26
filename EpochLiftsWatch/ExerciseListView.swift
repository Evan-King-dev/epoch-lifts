import SwiftUI
import WorkoutCore

/// The open visit's screen: the built-in exercises, each opening `SetView`, then End Visit.
///
/// Shows only `ExerciseType.defaults`. Custom exercises are stored on the phone and are
/// not shown until the phone and Watch exchange data (ADR-015).
struct ExerciseListView: View {
    var visit: GymVisit
    var recorder: SetRecorder

    var body: some View {
        NavigationStack {
            List {
                if let message = visit.problemMessage {
                    Text(message)
                }
                ForEach(ExerciseType.defaults) { exercise in
                    NavigationLink(exercise.name, value: exercise)
                }
                Button("End Visit") { visit.end() }
            }
            .navigationTitle("Exercises")
            .navigationDestination(for: ExerciseType.self) { exercise in
                SetView(exercise: exercise, visit: visit, recorder: recorder)
            }
        }
    }
}

#Preview {
    ExerciseListView(
        visit: GymVisit(onSessionLost: {}),
        recorder: SetRecorder(recordingFolder: WatchRecordingFolder(folder: .temporaryDirectory))
    )
}
