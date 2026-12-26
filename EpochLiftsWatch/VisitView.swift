import SwiftUI
import WorkoutCore

/// The Watch app's first screen: Start Visit, then the exercise list while the visit is open.
struct VisitView: View {
    var visit: GymVisit
    var recorder: SetRecorder

    var body: some View {
        switch visit.state {
        case .notStarted:
            Button("Start Visit") {
                Task { await visit.start() }
            }
        case .askingPermission:
            Text("Waiting for Health permission")
        case .starting:
            VStack {
                Text("Starting visit")
                Button("Cancel") { visit.end() }
            }
        case .open:
            ExerciseListView(visit: visit, recorder: recorder)
        }
    }
}

#Preview {
    VisitView(
        visit: GymVisit(onSessionLost: {}),
        recorder: SetRecorder(recordingFolder: WatchRecordingFolder(folder: .temporaryDirectory))
    )
}
