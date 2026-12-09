import SwiftUI
import WorkoutCore

/// Placeholder Watch screen until the skeleton screens land. Shows the first built-in
/// exercise so the Watch target is built against `WorkoutCore`.
struct ContentView: View {
    var body: some View {
        Text(ExerciseType.defaults.first?.name ?? "")
    }
}

#Preview {
    ContentView()
}
