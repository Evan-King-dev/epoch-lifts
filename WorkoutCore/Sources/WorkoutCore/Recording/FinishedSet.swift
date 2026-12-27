import Foundation

/// A recorded set from Finish until its recording and labels are both saved on the Watch (ADR-022).
///
/// Holds whatever isn't saved yet, so a failed save loses nothing and `save(in:)` can be called
/// again. Dropping the value is how a set is discarded. A recording that was already saved then
/// stays in the folder, and launch cleanup marks it as skipped.
public struct FinishedSet: Sendable {

    /// What the set is waiting for.
    public enum Step: Equatable, Sendable {
        /// The recording is only in memory.
        case recordingNotSaved
        /// The recording is saved, and the lifter hasn't pressed Done or Skip.
        case needsLabels
        /// The recording is saved, but its entered labels are only in memory.
        case labelsNotSaved
        /// Both files are saved.
        case saved
    }

    public private(set) var step: Step = .recordingNotSaved

    /// Whether the messy switch starts on, for a set that was cut short.
    public let startsMessy: Bool

    public let sampleCount: Int

    private let recordingID: UUID

    /// The recording, until it is saved.
    private var unsavedRecording: Recording?

    /// The entered labels, until they are saved.
    private var unsavedLabels: RecordingLabels?

    public init(recording: Recording, startsMessy: Bool) {
        self.startsMessy = startsMessy
        sampleCount = recording.samples.count
        recordingID = recording.header.recordingID
        unsavedRecording = recording
    }

    /// Keeps what the lifter entered, ready for `save(in:)`. `trueReps` is `nil` for Skip.
    /// Does nothing unless the set needs labels.
    public mutating func enterLabels(trueReps: Int?, isMessy: Bool) {
        guard step == .needsLabels else { return }
        unsavedLabels = RecordingLabels(recordingID: recordingID, trueReps: trueReps, isMessy: isMessy)
        step = .labelsNotSaved
    }

    /// Saves the part that isn't saved yet, the recording or its labels. If this throws, nothing
    /// changes and it can be called again. Does nothing if there is nothing to save.
    public mutating func save(in folder: WatchRecordingFolder) throws {
        if let recording = unsavedRecording {
            try folder.saveRecording(recording)
            unsavedRecording = nil
            step = .needsLabels
        } else if let labels = unsavedLabels {
            try folder.saveLabels(labels)
            unsavedLabels = nil
            step = .saved
        }
    }
}
