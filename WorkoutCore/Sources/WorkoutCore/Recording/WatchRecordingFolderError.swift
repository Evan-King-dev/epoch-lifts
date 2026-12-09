import Foundation

/// Why `WatchRecordingFolder` refused a change.
public enum WatchRecordingFolderError: Error, Equatable {
    /// Labels were given for a recording the folder doesn't hold, which would leave an orphan labels file.
    case noRecording(UUID)
}
