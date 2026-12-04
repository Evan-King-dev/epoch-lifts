/// Which side the Watch is worn on, or which side its crown faces. Raw values are saved in
/// recording headers (ADR-017) and must not change.
public enum WatchSide: String, Codable, Hashable, Sendable {
    case left
    case right
}
