/// Facts about the Watch and app at Start, copied into a recording's header (ADR-017).
///
/// The Watch app reads them from the system at each Start; `WorkoutCore` never does.
public struct RecordingDeviceFacts: Hashable, Sendable {
    /// The wrist the Watch is worn on, from the Watch's orientation setting.
    public var wrist: WatchSide

    /// The side the Digital Crown is on, from the Watch's orientation setting.
    public var crownSide: WatchSide

    /// The model identifier exactly as `hw.machine` returns it, simulator included.
    public var watchModel: String

    /// `CFBundleShortVersionString` of the running app.
    public var appVersion: String

    /// `CFBundleVersion` of the running app.
    public var appBuild: String

    public init(wrist: WatchSide, crownSide: WatchSide, watchModel: String, appVersion: String, appBuild: String) {
        self.wrist = wrist
        self.crownSide = crownSide
        self.watchModel = watchModel
        self.appVersion = appVersion
        self.appBuild = appBuild
    }
}
