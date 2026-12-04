/// One recorded set: its header and its samples, as held in memory until written once at Finish (ADR-017).
public struct Recording: Hashable, Sendable {
    public var header: RecordingHeader
    public var samples: [MotionSample]

    public init(header: RecordingHeader, samples: [MotionSample]) {
        self.header = header
        self.samples = samples
    }
}
