/// Which wrist the Watch is worn on, or which side of the Watch the Digital Crown is on, as the
/// wearer looks at the screen and as watchOS reports it. Raw values are saved in recording
/// headers (ADR-017) and must not change.
public enum WatchSide: String, Codable, Hashable, Sendable {
    case left
    case right
}
