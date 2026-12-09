/// One device-motion reading in CoreMotion's own units, before `RecordingDraft` converts it.
///
/// Plain numbers rather than `CMDeviceMotion`, so the conversion is tested without CoreMotion.
/// All values are in the Watch's own axes.
public struct RawMotionValues: Hashable, Sendable {
    /// Acceleration without gravity, in g.
    public var userAccelerationX: Double
    public var userAccelerationY: Double
    public var userAccelerationZ: Double

    /// Gravity in the Watch's frame, in g.
    public var gravityX: Double
    public var gravityY: Double
    public var gravityZ: Double

    /// Rotation rate, in rad/s.
    public var rotationRateX: Double
    public var rotationRateY: Double
    public var rotationRateZ: Double

    public init(
        userAccelerationX: Double, userAccelerationY: Double, userAccelerationZ: Double,
        gravityX: Double, gravityY: Double, gravityZ: Double,
        rotationRateX: Double, rotationRateY: Double, rotationRateZ: Double
    ) {
        self.userAccelerationX = userAccelerationX
        self.userAccelerationY = userAccelerationY
        self.userAccelerationZ = userAccelerationZ
        self.gravityX = gravityX
        self.gravityY = gravityY
        self.gravityZ = gravityZ
        self.rotationRateX = rotationRateX
        self.rotationRateY = rotationRateY
        self.rotationRateZ = rotationRateZ
    }
}
