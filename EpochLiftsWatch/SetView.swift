import SwiftUI
import WorkoutCore

/// The screen for recording one exercise's set: Start, then Finish, then the result.
struct SetView: View {
    let exercise: ExerciseType
    var visit: GymVisit
    var recorder: SetRecorder

    var body: some View {
        ScrollView {
            Text(exercise.name)
            if recorder.isRecording {
                Button("Finish") { recorder.finish() }
            } else {
                Button("Start") { recorder.start(exerciseID: exercise.id) }
            }
            if let message = recorder.stoppedEarlyMessage {
                Text(message)
            }
            switch recorder.state {
            case .idle:
                EmptyView()
            case .recording:
                Text("Recording")
            case .saved(let sampleCount):
                Text("Saved \(sampleCount) samples")
            case .failed(let message):
                Text(message)
            }
            if let message = visit.problemMessage {
                Text(message)
            }
        }
        // Leaving mid-set would hide Finish while the recorder keeps running.
        .navigationBarBackButtonHidden(recorder.isRecording)
        .onAppear { recorder.clearResult() }
    }
}

#Preview {
    SetView(
        exercise: ExerciseType.defaults[0],
        visit: GymVisit(onSessionLost: {}),
        recorder: SetRecorder(recordingFolder: WatchRecordingFolder(folder: .temporaryDirectory))
    )
}
