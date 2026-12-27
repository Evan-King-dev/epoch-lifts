import os
import SwiftUI
import WorkoutCore

/// The Watch app entry point and its composition root, the Watch counterpart of `EpochLiftsApp`.
@main struct EpochLiftsWatchApp: App {
    @State private var recorder: SetRecorder
    @State private var visit: GymVisit

    init() {
        let recordingFolder = WatchRecordingFolder(folder: Self.recordingsFolder)
        // Before any screen exists: cleanup marks every unlabelled recording as skipped, so it must
        // never run while a set is being labelled (ADR-022).
        let logger = Logger(subsystem: "EpochLifts", category: "LaunchCleanup")
        for error in recordingFolder.cleanUpAtLaunch() {
            logger.error("Launch cleanup failed: \(String(describing: error), privacy: .public)")
        }

        let recorder = SetRecorder(recordingFolder: recordingFolder)
        _recorder = State(initialValue: recorder)
        _visit = State(initialValue: GymVisit(onSessionLost: { recorder.saveAfterSessionLost() }))
    }

    var body: some Scene {
        WindowGroup {
            VisitView(visit: visit, recorder: recorder)
        }
    }

    /// The folder that holds recordings on the Watch, in Application Support (ADR-022).
    /// Changing it would hide recordings the phone hasn't confirmed.
    static let recordingsFolder: URL = .applicationSupportDirectory.appending(path: "Recordings")
}
