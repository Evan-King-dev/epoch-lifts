import CoreMotion
import Foundation
import Observation
import os
import WatchKit
import WorkoutCore

/// Records one set's wrist motion at a time and saves it on the Watch (ADR-022). The set
/// screen's ViewModel.
///
/// One instance lives for the whole app, since an app should have only one `CMMotionManager`.
@MainActor
@Observable
final class SetRecorder {

    /// Where the current set is between Start and its saved file.
    enum State: Equatable {
        case idle
        case recording
        case saved(sampleCount: Int)
        case failed(message: String)
    }

    private(set) var state: State = .idle

    /// Why samples stopped arriving before Finish, or `nil`. The samples so far can still be saved.
    private(set) var stoppedEarlyMessage: String?

    var isRecording: Bool { state == .recording }

    /// The set being recorded. Not observed: it changes 100 times a second and no view shows it.
    @ObservationIgnored private var draft: RecordingDraft?

    private let motionManager = CMMotionManager()
    private let recordingFolder: WatchRecordingFolder
    private let logger = Logger(subsystem: "EpochLifts", category: "SetRecorder")

    /// - Parameter recordingFolder: Where finished recordings are saved.
    init(recordingFolder: WatchRecordingFolder) {
        self.recordingFolder = recordingFolder
    }

    /// Starts recording a set of the given exercise. Does nothing if a set is already recording.
    func start(exerciseID: String) {
        guard !isRecording else { return }
        stoppedEarlyMessage = nil

        guard motionManager.isDeviceMotionAvailable else {
            state = .failed(message: "Motion data isn't available on this device.")
            return
        }

        draft = RecordingDraft(
            recordingID: UUID(),
            startedAt: Date(),
            exerciseID: exerciseID,
            setID: nil,
            deviceFacts: Self.currentDeviceFacts()
        )
        state = .recording

        motionManager.deviceMotionUpdateInterval = 1 / Double(RecordingFormat.sampleRateHz)
        // The queue must be the main one. This closure is main-actor isolated because the target
        // defaults to MainActor, and CoreMotion's handler type isn't Sendable, so the compiler
        // accepts any queue here but the app would crash on the first sample from another one.
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, error in
            self?.receive(motion, error: error)
        }
    }

    /// Stops recording and saves the set, even if no samples arrived. Does nothing if no set is
    /// recording. If saving fails, the error is shown and the recording is not kept.
    func finish() {
        guard isRecording, let recording = draft?.recording else { return }
        motionManager.stopDeviceMotionUpdates()
        draft = nil

        do {
            try recordingFolder.saveRecording(recording)
            state = .saved(sampleCount: recording.samples.count)
        } catch {
            logger.error("Saving a recording failed: \(String(describing: error), privacy: .public)")
            state = .failed(message: "The recording couldn't be saved: \(error.localizedDescription)")
        }
    }

    /// Saves the set right away when the workout session is lost, without waiting for Finish: watchOS
    /// can suspend or close the app once the session is gone. Does nothing if no set is recording.
    func saveAfterSessionLost() {
        guard isRecording else { return }
        if stoppedEarlyMessage == nil {
            stoppedEarlyMessage = "This set stopped early because the workout session ended."
        }
        finish()
    }

    /// Clears the last set's result, so one exercise's result isn't shown on another's screen.
    func clearResult() {
        guard !isRecording else { return }
        state = .idle
        stoppedEarlyMessage = nil
    }

    /// Adds one CoreMotion sample to the draft, and stops motion updates on an error or at the
    /// draft's time limit.
    private func receive(_ motion: CMDeviceMotion?, error: (any Error)?) {
        guard isRecording else { return }

        if let error {
            logger.error("Device motion failed: \(String(describing: error), privacy: .public)")
            stopEarly(message: "Motion data stopped: \(error.localizedDescription)")
            return
        }
        guard let motion else { return }

        draft?.append(timestamp: motion.timestamp, values: RawMotionValues(motion), receivedAt: Date())
        if draft?.reachedTimeLimit == true {
            stopEarly(message: "The 10-minute limit was reached.")
        }
    }

    private func stopEarly(message: String) {
        motionManager.stopDeviceMotionUpdates()
        stoppedEarlyMessage = message
    }

    /// Reads the wrist, crown side, model and app version from the system.
    private static func currentDeviceFacts() -> RecordingDeviceFacts {
        let device = WKInterfaceDevice.current()
        let info = Bundle.main.infoDictionary
        return RecordingDeviceFacts(
            wrist: device.wristLocation == .left ? .left : .right,
            crownSide: device.crownOrientation == .left ? .left : .right,
            watchModel: machineIdentifier(),
            appVersion: info?["CFBundleShortVersionString"] as? String ?? "unknown",
            appBuild: info?["CFBundleVersion"] as? String ?? "unknown"
        )
    }

    /// The model identifier from `hw.machine`, for example `Watch7,1`.
    private static func machineIdentifier() -> String {
        var size = 0
        guard sysctlbyname("hw.machine", nil, &size, nil, 0) == 0 else { return "unknown" }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("hw.machine", &bytes, &size, nil, 0) == 0 else { return "unknown" }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}

private extension RawMotionValues {
    /// Copies the values a recording keeps from a CoreMotion reading, units unchanged.
    init(_ motion: CMDeviceMotion) {
        self.init(
            userAccelerationX: motion.userAcceleration.x,
            userAccelerationY: motion.userAcceleration.y,
            userAccelerationZ: motion.userAcceleration.z,
            gravityX: motion.gravity.x,
            gravityY: motion.gravity.y,
            gravityZ: motion.gravity.z,
            rotationRateX: motion.rotationRate.x,
            rotationRateY: motion.rotationRate.y,
            rotationRateZ: motion.rotationRate.z
        )
    }
}
