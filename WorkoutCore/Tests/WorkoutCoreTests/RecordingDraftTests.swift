import Foundation
import Testing
import WorkoutCore

// MARK: - Test data

private let recordingID = UUID(uuidString: "0E9F3C2A-5B7D-4E61-8A2C-1D3F5B7A9C0E")!
private let setID = UUID(uuidString: "A1B2C3D4-E5F6-4789-8ABC-DEF012345678")!

/// The Start press, and later wall-clock times relative to it.
private let startedAt = Date(timeIntervalSince1970: 1_796_398_200)

/// A CoreMotion-style timestamp: seconds since the Watch booted, large enough that `Float32`
/// alone could not hold the difference between samples.
private let bootTimestamp = 1_000_000.123

private let deviceFacts = RecordingDeviceFacts(
    wrist: .left,
    crownSide: .right,
    watchModel: "Watch7,1",
    appVersion: "0.2.0",
    appBuild: "6"
)

private func makeDraft(exerciseID: String? = "bench-press", setID: UUID? = nil) -> RecordingDraft {
    RecordingDraft(recordingID: recordingID, startedAt: startedAt, exerciseID: exerciseID, setID: setID, deviceFacts: deviceFacts)
}

private let still = RawMotionValues(
    userAccelerationX: 0, userAccelerationY: 0, userAccelerationZ: 0,
    gravityX: 0, gravityY: -1, gravityZ: 0,
    rotationRateX: 0, rotationRateY: 0, rotationRateZ: 0
)

// MARK: - Header

struct RecordingDraftHeaderTests {

    @Test func headerCarriesTheIDsAndDeviceFacts() {
        let header = makeDraft(setID: setID).recording.header

        #expect(header.recordingID == recordingID)
        #expect(header.setID == setID)
        #expect(header.exerciseID == "bench-press")
        #expect(header.wrist == .left)
        #expect(header.crownSide == .right)
        #expect(header.watchModel == "Watch7,1")
        #expect(header.appVersion == "0.2.0")
        #expect(header.appBuild == "6")
        #expect(header.formatVersion == RecordingFormat.currentFormatVersion)
    }

    /// Stage 1 records with no logged set, and later recordings may have no exercise (ADR-017).
    @Test func setIDAndExerciseIDCanBeNil() {
        let header = makeDraft(exerciseID: nil, setID: nil).recording.header
        #expect(header.setID == nil)
        #expect(header.exerciseID == nil)
    }

    /// With no samples there is no first delivery, so the Start press is the best start date.
    @Test func zeroSamplesUseStartedAtAsStartDate() {
        let recording = makeDraft().recording
        #expect(recording.samples.isEmpty)
        #expect(recording.header.startDate == startedAt)
    }

    /// Time zero is the first sample, so the start date is when that sample was delivered.
    @Test func startDateIsWhenTheFirstSampleWasDelivered() {
        var draft = makeDraft()
        draft.append(timestamp: bootTimestamp, values: still, receivedAt: startedAt.addingTimeInterval(0.4))
        draft.append(timestamp: bootTimestamp + 0.01, values: still, receivedAt: startedAt.addingTimeInterval(0.5))
        #expect(draft.recording.header.startDate == startedAt.addingTimeInterval(0.4))
    }

    /// An encoded draft reads back, so the Watch can write it with `RecordingFormat.write`.
    @Test func recordingRoundTripsThroughTheFormat() throws {
        var draft = makeDraft()
        draft.append(timestamp: bootTimestamp, values: still, receivedAt: startedAt)
        let recording = draft.recording
        #expect(try RecordingFormat.decode(RecordingFormat.encode(recording)) == recording)
    }
}

// MARK: - Samples

struct RecordingDraftSampleTests {

    @Test func firstSampleIsTimeZero() throws {
        var draft = makeDraft()
        let kept = draft.append(timestamp: bootTimestamp, values: still, receivedAt: startedAt)
        #expect(kept)
        #expect(try #require(draft.recording.samples.first).time == 0)
    }

    /// Subtracting in `Double` before converting keeps 10 ms steps; converting each timestamp to
    /// `Float32` first would round them to multiples of 0.0625 s at this uptime.
    @Test func timeIsSubtractedInDoubleBeforeConvertingToFloat() {
        var draft = makeDraft()
        for step in 0..<5 {
            draft.append(timestamp: bootTimestamp + Double(step) * 0.01, values: still, receivedAt: startedAt)
        }
        let times = draft.recording.samples.map(\.time)
        let expected = (0..<5).map { Float((bootTimestamp + Double($0) * 0.01) - bootTimestamp) }

        #expect(times == expected)
        #expect(abs(times[1] - 0.01) < 1e-6)
        #expect(abs(times[4] - 0.04) < 1e-6)
    }

    /// CoreMotion's acceleration and gravity are in g; the file stores m/s² (ADR-017).
    @Test func accelerationAndGravityAreConvertedFromGToMetresPerSecondSquared() throws {
        let values = RawMotionValues(
            userAccelerationX: 1, userAccelerationY: -0.5, userAccelerationZ: 0.25,
            gravityX: 0.1, gravityY: -1, gravityZ: 2,
            rotationRateX: 0, rotationRateY: 0, rotationRateZ: 0
        )
        var draft = makeDraft()
        draft.append(timestamp: bootTimestamp, values: values, receivedAt: startedAt)
        let sample = try #require(draft.recording.samples.first)

        #expect(sample.userAccelerationX == Float(1 * 9.80665))
        #expect(sample.userAccelerationY == Float(-0.5 * 9.80665))
        #expect(sample.userAccelerationZ == Float(0.25 * 9.80665))
        #expect(sample.gravityX == Float(0.1 * 9.80665))
        #expect(sample.gravityY == Float(-1 * 9.80665))
        #expect(sample.gravityZ == Float(2 * 9.80665))
    }

    @Test func rotationRateIsUnchanged() throws {
        let values = RawMotionValues(
            userAccelerationX: 0, userAccelerationY: 0, userAccelerationZ: 0,
            gravityX: 0, gravityY: 0, gravityZ: 0,
            rotationRateX: 1.5, rotationRateY: -3.25, rotationRateZ: 0.1
        )
        var draft = makeDraft()
        draft.append(timestamp: bootTimestamp, values: values, receivedAt: startedAt)
        let sample = try #require(draft.recording.samples.first)

        #expect(sample.rotationRateX == 1.5)
        #expect(sample.rotationRateY == -3.25)
        #expect(sample.rotationRateZ == Float(0.1))
    }

    /// Each value lands in its own column, in `RecordingFormat.axes` order, checked through the
    /// encoded file so a swapped field can't hide.
    @Test func valuesLandInAxisOrder() throws {
        let values = RawMotionValues(
            userAccelerationX: 1, userAccelerationY: 2, userAccelerationZ: 3,
            gravityX: 4, gravityY: 5, gravityZ: 6,
            rotationRateX: 7, rotationRateY: 8, rotationRateZ: 9
        )
        var draft = makeDraft()
        draft.append(timestamp: bootTimestamp, values: values, receivedAt: startedAt)

        let file = try RecordingFormat.encode(draft.recording)
        let row = file.suffix(40)
        let columns = stride(from: row.startIndex, to: row.endIndex, by: 4).map { index in
            Float(bitPattern: UInt32(row[index]) | UInt32(row[index + 1]) << 8 | UInt32(row[index + 2]) << 16 | UInt32(row[index + 3]) << 24)
        }
        let g = 9.80665

        #expect(RecordingFormat.axes.map(\.name) == [
            "userAccelerationX", "userAccelerationY", "userAccelerationZ",
            "gravityX", "gravityY", "gravityZ",
            "rotationRateX", "rotationRateY", "rotationRateZ",
        ])
        #expect(columns == [0, Float(1 * g), Float(2 * g), Float(3 * g), Float(4 * g), Float(5 * g), Float(6 * g), 7, 8, 9])
    }

    /// A sample timed before the first one is kept as given, with a negative time, in arrival order.
    @Test func negativeTimesAreKeptInArrivalOrder() {
        var draft = makeDraft()
        let kept = [
            draft.append(timestamp: bootTimestamp, values: still, receivedAt: startedAt),
            draft.append(timestamp: bootTimestamp - 0.02, values: still, receivedAt: startedAt),
            draft.append(timestamp: bootTimestamp + 0.01, values: still, receivedAt: startedAt),
        ]
        #expect(kept == [true, true, true])

        let times = draft.recording.samples.map(\.time)
        #expect(times == [
            0,
            Float((bootTimestamp - 0.02) - bootTimestamp),
            Float((bootTimestamp + 0.01) - bootTimestamp),
        ])
        #expect(times[1] < 0)
    }
}

// MARK: - Time limit

struct RecordingDraftTimeLimitTests {

    @Test func timeLimitIsTenMinutes() {
        #expect(RecordingDraft.timeLimit == 600)
    }

    @Test func sampleJustUnderTheLimitIsKept() {
        var draft = makeDraft()
        draft.append(timestamp: bootTimestamp, values: still, receivedAt: startedAt)

        let kept = draft.append(timestamp: bootTimestamp + 599.99, values: still, receivedAt: startedAt)

        #expect(kept)
        #expect(!draft.reachedTimeLimit)
        #expect(draft.recording.samples.count == 2)
    }

    @Test func sampleAtTheLimitIsRejectedAndSetsTheFlag() {
        var draft = makeDraft()
        draft.append(timestamp: bootTimestamp, values: still, receivedAt: startedAt)

        let kept = draft.append(timestamp: bootTimestamp + 600, values: still, receivedAt: startedAt)

        #expect(!kept)
        #expect(draft.reachedTimeLimit)
        #expect(draft.recording.samples.count == 1)
    }

    /// Once the limit is reached the recording is over, even for a sample that would fit.
    @Test func everyAppendAfterTheLimitIsRejected() {
        var draft = makeDraft()
        draft.append(timestamp: bootTimestamp, values: still, receivedAt: startedAt)
        draft.append(timestamp: bootTimestamp + 600, values: still, receivedAt: startedAt)

        let kept = draft.append(timestamp: bootTimestamp + 1, values: still, receivedAt: startedAt)

        #expect(!kept)
        #expect(draft.reachedTimeLimit)
        #expect(draft.recording.samples.count == 1)
    }

    /// The limit counts from the first sample, not from the Start press.
    @Test func limitCountsFromTheFirstSample() {
        var draft = makeDraft()
        draft.append(timestamp: bootTimestamp, values: still, receivedAt: startedAt.addingTimeInterval(30))
        let kept = draft.append(timestamp: bootTimestamp + 599, values: still, receivedAt: startedAt.addingTimeInterval(629))
        #expect(kept)
        #expect(!draft.reachedTimeLimit)
    }

    @Test func newDraftHasNotReachedTheLimit() {
        #expect(!makeDraft().reachedTimeLimit)
    }
}
