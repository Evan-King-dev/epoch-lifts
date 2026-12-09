import SwiftUI
import WorkoutCore

/// The screen for one exercise's set. Start is disabled until Watch recording is built.
struct SetView: View {
    let exercise: ExerciseType

    var body: some View {
        VStack {
            Text(exercise.name)
            Button("Start") {}
                .disabled(true)
            Text("Recording comes in a later update.")
                .font(.footnote)
        }
    }
}

#Preview {
    SetView(exercise: ExerciseType.defaults[0])
}
