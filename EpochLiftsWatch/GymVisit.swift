import Foundation
import HealthKit
import Observation
import os

/// One gym visit at a time, from Start Visit to End Visit, and the workout session that keeps the
/// app and its motion data running while the wrist is down (ADR-022).
///
/// Nothing is saved to Health: saving needs a workout builder, and this never creates one. A visit
/// can be open without a session, after a denied permission or a failure. Sets can still be
/// recorded then, and `problemMessage` says what is wrong.
@MainActor
@Observable
final class GymVisit: NSObject {

    /// Where the visit is between Start Visit and End Visit.
    enum State {
        case notStarted
        case askingPermission
        case starting
        case open
    }

    private(set) var state: State = .notStarted

    /// Why the open visit has no workout session, or `nil` if it has one.
    private(set) var problemMessage: String?

    /// The current session. Kept after `end()` so it isn't released while it is still ending.
    @ObservationIgnored private var session: HKWorkoutSession?

    private let healthStore = HKHealthStore()
    private let onSessionLost: () -> Void
    private let logger = Logger(subsystem: "EpochLifts", category: "GymVisit")

    /// - Parameter onSessionLost: Called when the session stops without `end()`, so a set being
    ///   recorded can be saved before watchOS suspends the app.
    init(onSessionLost: @escaping () -> Void) {
        self.onSessionLost = onSessionLost
        super.init()
    }

    /// Asks for permission if needed and starts the workout session. The visit opens once the
    /// session is running, or without one if it can't run. Does nothing if a visit has started.
    func start() async {
        guard state == .notStarted else { return }
        state = .askingPermission
        problemMessage = nil

        guard HKHealthStore.isHealthDataAvailable() else {
            openWithoutSession(reason: "Health isn't available on this device.")
            return
        }

        let workoutType = HKObjectType.workoutType()
        do {
            try await healthStore.requestAuthorization(toShare: [workoutType], read: [])
        } catch {
            logger.error("Asking for Health permission failed: \(String(describing: error), privacy: .public)")
            openWithoutSession(reason: "Health permission couldn't be requested.")
            return
        }
        // The request also succeeds when permission is refused, so the answer is read separately.
        guard healthStore.authorizationStatus(for: workoutType) == .sharingAuthorized else {
            openWithoutSession(reason: "Epoch Lifts isn't allowed to use workouts. You can allow it in the Health settings.")
            return
        }

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        do {
            let session = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
            session.delegate = self
            self.session = session
            state = .starting
            session.startActivity(with: Date())
        } catch {
            logger.error("Creating a workout session failed: \(String(describing: error), privacy: .public)")
            openWithoutSession(reason: "The workout session couldn't start.")
        }
    }

    /// Ends the visit and its workout session.
    func end() {
        state = .notStarted
        problemMessage = nil
        session?.end()
    }

    private func openWithoutSession(reason: String) {
        session = nil
        problemMessage = "\(reason) Recording may pause when your wrist is down. To try again, end this visit and start a new one."
        state = .open
    }

    private func sessionStarted(_ startedSession: HKWorkoutSession) {
        guard startedSession === session, state == .starting else { return }
        state = .open
    }

    /// Handles a session that stopped without `end()`. A failure is reported twice, as an error and
    /// then as a state change; the second is ignored because `session` is already `nil`.
    ///
    /// Only a visit that is starting or open can lose its session. While permission is being asked,
    /// `session` is still the previous visit's, whose "ended" can arrive late.
    private func sessionStopped(_ stoppedSession: HKWorkoutSession, reason: String) {
        guard stoppedSession === session, state == .starting || state == .open else { return }
        openWithoutSession(reason: reason)
        onSessionLost()
    }
}

/// HealthKit calls these on a background queue, so they are `nonisolated` and switch to the main
/// actor before touching the visit's state.
extension GymVisit: nonisolated HKWorkoutSessionDelegate {

    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {
        Task { @MainActor in
            switch toState {
            case .running:
                sessionStarted(workoutSession)
            case .stopped, .ended:
                sessionStopped(workoutSession, reason: "The workout session ended.")
            default:
                break
            }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        let startedElsewhere = (error as? HKError)?.code == .errorAnotherWorkoutSessionStarted
        let description = String(describing: error)
        Task { @MainActor in
            logger.error("The workout session failed: \(description, privacy: .public)")
            sessionStopped(
                workoutSession,
                reason: startedElsewhere ? "Another app started a workout." : "The workout session failed."
            )
        }
    }
}
