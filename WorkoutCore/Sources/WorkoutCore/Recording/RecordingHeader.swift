import Foundation

/// The JSON header at the start of a recording file: facts known when recording started (ADR-017).
///
/// The property names are the saved JSON keys and must not change. New fields must be optional.
public struct RecordingHeader: Codable, Hashable, Sendable {
    /// The recording format version this header was written with.
    public let formatVersion: Int

    /// The recording's identity. Readers use this, never the file name, which can be changed by
    /// copying (for example `<ID> 2.bin`). Saved uppercase, like `LoggedSet.id`.
    public var recordingID: UUID

    /// The logged set this recording belongs to, or `nil` in recording mode.
    public var setID: UUID?

    /// The exercise's `ExerciseType.id`, or `nil` if none was picked.
    public var exerciseID: String?

    /// When the first sample's time was zero. Saved as an ISO 8601 UTC string with milliseconds.
    public var startDate: Date

    /// The rate the Watch asked for. Real timing is each sample's `time`.
    public let sampleRateHz: Int

    /// The sample columns after `time`, in file order. Always `RecordingFormat.axes` in version 1.
    public let axes: [RecordingAxis]

    /// The wrist the Watch was worn on. Together with `crownSide`, it decides the axes' signs.
    public var wrist: WatchSide

    /// The side the Digital Crown faced.
    public var crownSide: WatchSide

    /// The Watch model identifier from `hw.machine`, for example `Watch7,1`.
    public var watchModel: String

    /// `CFBundleShortVersionString` of the app that recorded.
    public var appVersion: String

    /// `CFBundleVersion` of the app that recorded, since TestFlight builds can share a version.
    public var appBuild: String

    public init(
        recordingID: UUID = UUID(),
        setID: UUID?,
        exerciseID: String?,
        startDate: Date,
        wrist: WatchSide,
        crownSide: WatchSide,
        watchModel: String,
        appVersion: String,
        appBuild: String
    ) {
        self.formatVersion = RecordingFormat.currentFormatVersion
        self.recordingID = recordingID
        self.setID = setID
        self.exerciseID = exerciseID
        self.startDate = startDate
        self.sampleRateHz = RecordingFormat.sampleRateHz
        self.axes = RecordingFormat.axes
        self.wrist = wrist
        self.crownSide = crownSide
        self.watchModel = watchModel
        self.appVersion = appVersion
        self.appBuild = appBuild
    }
}
