/// One row of a recording: a time and nine motion values, stored exactly as given (ADR-017).
///
/// The recorder converts to SI units before making a sample; this type does no conversion.
public struct MotionSample: Hashable, Sendable {
    /// Seconds since the recording started.
    public var time: Float

    /// Acceleration without gravity, in m/s².
    public var userAccelerationX: Float
    public var userAccelerationY: Float
    public var userAccelerationZ: Float

    /// Gravity in the Watch's frame, in m/s².
    public var gravityX: Float
    public var gravityY: Float
    public var gravityZ: Float

    /// Rotation rate, in rad/s.
    public var rotationRateX: Float
    public var rotationRateY: Float
    public var rotationRateZ: Float

    public init(
        time: Float,
        userAccelerationX: Float, userAccelerationY: Float, userAccelerationZ: Float,
        gravityX: Float, gravityY: Float, gravityZ: Float,
        rotationRateX: Float, rotationRateY: Float, rotationRateZ: Float
    ) {
        self.time = time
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

extension MotionSample {
    /// The values in file order: `time`, then the axes in `RecordingFormat.axes` order.
    var columns: [Float] {
        [
            time,
            userAccelerationX, userAccelerationY, userAccelerationZ,
            gravityX, gravityY, gravityZ,
            rotationRateX, rotationRateY, rotationRateZ,
        ]
    }

    /// Makes a sample from values in file order. `columns` must hold exactly 10 values.
    init(columns c: [Float]) {
        self.init(
            time: c[0],
            userAccelerationX: c[1], userAccelerationY: c[2], userAccelerationZ: c[3],
            gravityX: c[4], gravityY: c[5], gravityZ: c[6],
            rotationRateX: c[7], rotationRateY: c[8], rotationRateZ: c[9]
        )
    }
}
