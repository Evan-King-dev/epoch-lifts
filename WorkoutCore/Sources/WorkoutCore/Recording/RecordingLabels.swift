import Foundation

/// What the lifter entered after a recorded set, saved as `<ID>.labels.json` next to the recording (ADR-022).
///
/// The property names are the saved JSON keys and must not change. New fields must be optional.
public struct RecordingLabels: Codable, Hashable, Sendable {
    /// The labels format version, counted separately from the recording format.
    public let formatVersion: Int

    /// The `RecordingHeader.recordingID` these labels belong to.
    public var recordingID: UUID

    /// The rep count entered with the crown, or `nil` if the lifter pressed Skip.
    public var trueReps: Int?

    /// Whether the set was outside a normal set (a bumped machine, Finish pressed late, the 10-minute cap).
    public var isMessy: Bool

    public init(recordingID: UUID, trueReps: Int?, isMessy: Bool) {
        self.formatVersion = RecordingFormat.currentLabelsFormatVersion
        self.recordingID = recordingID
        self.trueReps = trueReps
        self.isMessy = isMessy
    }
}
