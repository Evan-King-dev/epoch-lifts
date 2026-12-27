import SwiftUI
import WorkoutCore

/// The screen for recording one exercise's set: Start, Finish, the rep count, then the result.
struct SetView: View {
    let exercise: ExerciseType
    var visit: GymVisit
    var recorder: SetRecorder

    var body: some View {
        // Each step has its own scroll view, so a new step starts at the top.
        VStack {
            switch recorder.state {
            case .idle, .recording, .saved, .couldNotStart:
                recordingControls
            case .needsLabels(let startsMessy):
                RepEntryView(startsMessy: startsMessy) { trueReps, isMessy in
                    recorder.saveLabels(trueReps: trueReps, isMessy: isMessy)
                }
            case .recordingNotSaved(let message):
                FailedSaveView(
                    message: message,
                    discardWarning: "This set's recording will be lost.",
                    tryAgain: { recorder.tryAgain() },
                    discard: { recorder.discard() }
                )
            case .labelsNotSaved(let message):
                FailedSaveView(
                    message: message,
                    discardWarning: "The rep count will be lost. The recording stays on the Watch without a count.",
                    tryAgain: { recorder.tryAgain() },
                    discard: { recorder.discard() }
                )
            }
        }
        // Leaving would hide the controls of a set that is still recording or not fully saved.
        .navigationBarBackButtonHidden(recorder.hasOpenSet)
        .onAppear { recorder.clearResult() }
    }

    /// Start or Finish, with the last set's result.
    private var recordingControls: some View {
        ScrollView {
            Text(exercise.name)
            if recorder.isRecording {
                Button("Finish") { recorder.finish() }
                Text("Recording")
            } else {
                Button("Start") { recorder.start(exerciseID: exercise.id) }
            }
            if case .saved(let sampleCount) = recorder.state {
                Text("Saved \(sampleCount) samples")
            }
            if let message = recorder.stoppedEarlyMessage {
                Text(message)
            }
            if case .couldNotStart(let message) = recorder.state {
                Text(message)
            }
            if let message = visit.problemMessage {
                Text(message)
            }
        }
    }
}

#Preview {
    SetView(
        exercise: ExerciseType.defaults[0],
        visit: GymVisit(onSessionLost: {}),
        recorder: SetRecorder(recordingFolder: WatchRecordingFolder(folder: .temporaryDirectory))
    )
}
