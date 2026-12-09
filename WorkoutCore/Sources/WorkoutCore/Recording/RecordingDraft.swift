import Foundation

/// A recording in progress: collects one set's samples between Start and Finish and builds its
/// `Recording` (ADR-017, ADR-022). A builder for one set, made at Start and never reused.
///
/// Pure: it never reads a clock. The caller passes the Start time and each sample's delivery time.
public struct RecordingDraft: Sendable {
    /// The longest recording, counted from the first sample: 10 minutes.
    public static let timeLimit: Double = 600

    /// Standard gravity, for converting CoreMotion's g to m/s² (ADR-006).
    static let metresPerSecondSquaredPerG = 9.80665

    /// True once a sample at or past `timeLimit` arrived. Every later sample is rejected, and the
    /// Watch should end the recording and mark it messy.
    public private(set) var reachedTimeLimit = false

    private let recordingID: UUID
    private let startedAt: Date
    private let exerciseID: String?
    private let setID: UUID?
    private let deviceFacts: RecordingDeviceFacts

    private var samples: [MotionSample] = []
    private var firstTimestamp: Double?
    private var firstReceivedAt: Date?

    /// Starts a draft at the Start press. `startedAt` is the start date only if no sample arrives.
    public init(recordingID: UUID, startedAt: Date, exerciseID: String?, setID: UUID?, deviceFacts: RecordingDeviceFacts) {
        self.recordingID = recordingID
        self.startedAt = startedAt
        self.exerciseID = exerciseID
        self.setID = setID
        self.deviceFacts = deviceFacts
    }

    /// Adds one CoreMotion sample. Returns whether it was kept.
    ///
    /// `timestamp` is CoreMotion's, in seconds on any steady clock; time zero is the first
    /// sample's. The difference is taken in `Double` before converting to `Float`, since the
    /// timestamps themselves are too large for `Float` to keep milliseconds. Samples timed before
    /// the first are kept, with a negative time, in arrival order. Acceleration and gravity are
    /// converted from g to m/s²; rotation rates are already in rad/s.
    @discardableResult
    public mutating func append(timestamp: Double, values: RawMotionValues, receivedAt: Date) -> Bool {
        guard !reachedTimeLimit else { return false }

        let time = timestamp - (firstTimestamp ?? timestamp)
        guard time < Self.timeLimit else {
            reachedTimeLimit = true
            return false
        }
        if firstTimestamp == nil {
            firstTimestamp = timestamp
            firstReceivedAt = receivedAt
        }

        let g = Self.metresPerSecondSquaredPerG
        samples.append(MotionSample(
            time: Float(time),
            userAccelerationX: Float(values.userAccelerationX * g),
            userAccelerationY: Float(values.userAccelerationY * g),
            userAccelerationZ: Float(values.userAccelerationZ * g),
            gravityX: Float(values.gravityX * g),
            gravityY: Float(values.gravityY * g),
            gravityZ: Float(values.gravityZ * g),
            rotationRateX: Float(values.rotationRateX),
            rotationRateY: Float(values.rotationRateY),
            rotationRateZ: Float(values.rotationRateZ)
        ))
        return true
    }

    /// The recording so far. Its start date is when the first sample was delivered, so it is
    /// late by CoreMotion's delivery delay; with no samples, it is the Start press.
    public var recording: Recording {
        let header = RecordingHeader(
            recordingID: recordingID,
            setID: setID,
            exerciseID: exerciseID,
            startDate: firstReceivedAt ?? startedAt,
            wrist: deviceFacts.wrist,
            crownSide: deviceFacts.crownSide,
            watchModel: deviceFacts.watchModel,
            appVersion: deviceFacts.appVersion,
            appBuild: deviceFacts.appBuild
        )
        return Recording(header: header, samples: samples)
    }
}
