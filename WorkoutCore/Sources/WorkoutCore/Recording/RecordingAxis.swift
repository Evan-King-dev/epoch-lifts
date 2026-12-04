/// One column of a recording's samples, as listed in its header (ADR-017).
public struct RecordingAxis: Codable, Hashable, Sendable {
    /// The axis name, for example `userAccelerationX`.
    public let name: String

    /// The unit as plain ASCII: `m/s^2` or `rad/s`.
    public let unit: String

    public init(name: String, unit: String) {
        self.name = name
        self.unit = unit
    }
}
