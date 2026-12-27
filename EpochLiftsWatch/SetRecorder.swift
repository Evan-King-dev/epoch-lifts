import CoreMotion
import Foundation
import Observation
import os
import WatchKit
import WorkoutCore

/// Records one set's wrist motion at a time, then saves it and its labels on the Watch (ADR-022).
/// The set screen's ViewModel.
///
/// A set stays here until its recording and labels are saved or the lifter discards it, and no
/// new set can start before then.
///
/// One instance lives for the whole app, since an app should have only one `CMMotionManager`.
@MainActor
@Observable
final class SetRecorder {

    /// Where the current set is between Start and its saved files.
    enum State: Equatable {
        case idle
        case recording
        /// The recording is saved and waits for the rep count.
        case needsLabels(startsMessy: Bool)
        case recordingNotSaved(message: String)
        case labelsNotSaved(message: String)
        case saved(sampleCount: Int)
        /// Recording couldn't start, so there is no set to keep.
        case couldNotStart(message: String)
    }

    private(set) var state: State = .idle

    /// Why the set ended before Finish was pressed, or `nil`. Such a set starts as messy.
    private(set) var stoppedEarlyMessage: String?

    var isRecording: Bool { state == .recording }

    /// Whether a set is being recorded, or is finished but not fully saved.
    var hasOpenSet: Bool { isRecording || finishedSet != nil }

    /// The finished set until it is saved or discarded.
    private var finishedSet: FinishedSet?

    /// The set being recorded. Not observed: it changes 100 times a second and no view shows it.
    @ObservationIgnored private var draft: RecordingDraft?

    private let motionManager = CMMotionManager()
    private let recordingFolder: WatchRecordingFolder
    private let logger = Logger(subsystem: "EpochLifts", category: "SetRecorder")

    /// - Parameter recordingFolder: Where finished recordings are saved.
    init(recordingFolder: WatchRecordingFolder) {
        self.recordingFolder = recordingFolder
    }

    /// Starts recording a set of the given exercise. Does nothing while another set is
    /// recording or not fully saved, so that set is never replaced.
    func start(exerciseID: String) {
        guard !hasOpenSet else { return }
        stoppedEarlyMessage = nil

        guard motionManager.isDeviceMotionAvailable else {
            state = .couldNotStart(message: "Motion data isn't available on this device.")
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
    /// recording. If saving fails, the set is kept for `tryAgain()`.
    func finish() {
        guard isRecording, let recording = draft?.recording else { return }
        motionManager.stopDeviceMotionUpdates()
        draft = nil
        finishedSet = FinishedSet(recording: recording, startsMessy: stoppedEarlyMessage != nil)
        saveFinishedSet()
    }

    /// Saves what the lifter entered after the set. `trueReps` is `nil` for Skip.
    /// If saving fails, the labels are kept for `tryAgain()`.
    func saveLabels(trueReps: Int?, isMessy: Bool) {
        finishedSet?.enterLabels(trueReps: trueReps, isMessy: isMessy)
        saveFinishedSet()
    }

    /// Repeats the save that failed.
    func tryAgain() {
        saveFinishedSet()
    }

    /// Gives up on what couldn't be saved. If the recording is already on the Watch it stays, and
    /// the next launch marks it as skipped (`WatchRecordingFolder.cleanUpAtLaunch()`).
    func discard() {
        guard finishedSet != nil else { return }
        logger.notice("An unsaved set was discarded")
        finishedSet = nil
        clearResult()
    }

    /// Saves the set right away when the workout session is lost, without waiting for Finish: watchOS
    /// can suspend or close the app once the session is gone. Does nothing if no set is recording.
    func saveAfterSessionLost() {
        guard isRecording else { return }
        stopEarly(message: "This set stopped early because the workout session ended.")
    }

    /// Saves the part of the finished set that isn't saved yet, and shows what is needed next.
    private func saveFinishedSet() {
        guard var set = finishedSet else { return }
        var message = ""
        do {
            try set.save(in: recordingFolder)
        } catch {
            logger.error("Saving a set failed: \(String(describing: error), privacy: .public)")
            message = error.localizedDescription
        }

        switch set.step {
        case .recordingNotSaved:
            state = .recordingNotSaved(message: "The recording couldn't be saved: \(message)")
        case .needsLabels:
            state = .needsLabels(startsMessy: set.startsMessy)
        case .labelsNotSaved:
            state = .labelsNotSaved(message: "The rep count couldn't be saved: \(message)")
        case .saved:
            state = .saved(sampleCount: set.sampleCount)
        }
        finishedSet = set.step == .saved ? nil : set
    }

    /// Clears the last set's result, so one exercise's result isn't shown on another's screen.
    /// Does nothing while a set is recording or not fully saved.
    func clearResult() {
        guard !hasOpenSet else { return }
        state = .idle
        stoppedEarlyMessage = nil
    }

    /// Adds one CoreMotion sample to the draft, and ends the set on an error or at the draft's
    /// time limit.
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

    /// Ends the set without waiting for Finish, so its samples are saved while the app is running.
    private func stopEarly(message: String) {
        stoppedEarlyMessage = message
        finish()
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
