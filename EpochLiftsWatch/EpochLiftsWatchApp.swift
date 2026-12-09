import SwiftUI

/// The Watch app entry point and its composition root, the Watch counterpart of `EpochLiftsApp`.
@main struct EpochLiftsWatchApp: App {
    var body: some Scene {
        WindowGroup {
            ExerciseListView()
        }
    }
}
