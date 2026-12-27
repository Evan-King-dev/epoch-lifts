import Foundation
import Testing
import WorkoutCore

// MARK: - Test data

/// A recordings folder in the temporary directory that can be made read-only, so saves fail.
private struct TestFolder {
    let url = FileManager.default.temporaryDirectory.appending(path: "FinishedSetTests-\(UUID().uuidString)")
    var recordings: WatchRecordingFolder { WatchRecordingFolder(folder: url) }

    init() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func setWritable(_ isWritable: Bool) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: isWritable ? 0o755 : 0o555],
            ofItemAtPath: url.path(percentEncoded: false)
        )
    }

    func fileNames() throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: url.path(percentEncoded: false)))
    }

    func remove() {
        try? setWritable(true)
        try? FileManager.default.removeItem(at: url)
    }
}

/// A recording with one sample, so a test can tell that the samples survived.
private func makeRecording(id: UUID) -> Recording {
    var draft = RecordingDraft(
        recordingID: id,
        startedAt: Date(timeIntervalSince1970: 1_796_398_200),
        exerciseID: "bench-press",
        setID: nil,
        deviceFacts: RecordingDeviceFacts(
            wrist: .left, crownSide: .right, watchModel: "Watch7,1", appVersion: "0.2.0", appBuild: "6"
        )
    )
    draft.append(
        timestamp: 100,
        values: RawMotionValues(
            userAccelerationX: 1, userAccelerationY: 2, userAccelerationZ: 3,
            gravityX: 0, gravityY: 0, gravityZ: -1,
            rotationRateX: 4, rotationRateY: 5, rotationRateZ: 6
        ),
        receivedAt: Date(timeIntervalSince1970: 1_796_398_201)
    )
    return draft.recording
}

// MARK: - Saving

struct FinishedSetTests {

    @Test func savesTheRecordingThenItsLabels() throws {
        let folder = try TestFolder()
        defer { folder.remove() }
        let id = UUID()
        var set = FinishedSet(recording: makeRecording(id: id), startsMessy: false)
        #expect(set.step == .recordingNotSaved)

        try set.save(in: folder.recordings)
        #expect(set.step == .needsLabels)
        #expect(try folder.recordings.unconfirmedRecordingIDs().isEmpty)

        set.enterLabels(trueReps: 8, isMessy: true)
        #expect(set.step == .labelsNotSaved)
        try set.save(in: folder.recordings)

        #expect(set.step == .saved)
        #expect(try folder.recordings.labels(for: id) == RecordingLabels(recordingID: id, trueReps: 8, isMessy: true))
        #expect(try folder.recordings.unconfirmedRecordingIDs() == [id])
    }

    /// Skip has no count, but a set marked messy stays messy.
    @Test func skipKeepsTheMessyFlag() throws {
        let folder = try TestFolder()
        defer { folder.remove() }
        let id = UUID()
        var set = FinishedSet(recording: makeRecording(id: id), startsMessy: true)
        #expect(set.startsMessy)
        try set.save(in: folder.recordings)

        set.enterLabels(trueReps: nil, isMessy: set.startsMessy)
        try set.save(in: folder.recordings)

        #expect(try folder.recordings.labels(for: id) == RecordingLabels(recordingID: id, trueReps: nil, isMessy: true))
    }

    /// A failed recording save keeps every sample in memory, through repeated failures.
    @Test func recordingSurvivesFailedSaves() throws {
        let folder = try TestFolder()
        defer { folder.remove() }
        let id = UUID()
        let recording = makeRecording(id: id)
        var set = FinishedSet(recording: recording, startsMessy: false)
        try folder.setWritable(false)

        #expect(throws: (any Error).self) { try set.save(in: folder.recordings) }
        #expect(throws: (any Error).self) { try set.save(in: folder.recordings) }
        #expect(set.step == .recordingNotSaved)
        #expect(try folder.fileNames().isEmpty)

        try folder.setWritable(true)
        try set.save(in: folder.recordings)

        #expect(set.step == .needsLabels)
        #expect(try RecordingFormat.read(from: folder.recordings.recordingFileURL(for: id)) == recording)
    }

    /// The retry saves only the labels: writing the recording again would throw, since it exists.
    @Test func labelsSurviveAFailedSave() throws {
        let folder = try TestFolder()
        defer { folder.remove() }
        let id = UUID()
        var set = FinishedSet(recording: makeRecording(id: id), startsMessy: false)
        try set.save(in: folder.recordings)
        set.enterLabels(trueReps: 12, isMessy: true)
        try folder.setWritable(false)

        #expect(throws: (any Error).self) { try set.save(in: folder.recordings) }
        #expect(set.step == .labelsNotSaved)

        try folder.setWritable(true)
        try set.save(in: folder.recordings)

        #expect(set.step == .saved)
        #expect(try folder.recordings.labels(for: id) == RecordingLabels(recordingID: id, trueReps: 12, isMessy: true))
    }

    /// Labels are only accepted once the recording is saved, and only once.
    @Test func labelsAreIgnoredUnlessNeeded() throws {
        let folder = try TestFolder()
        defer { folder.remove() }
        let id = UUID()
        var set = FinishedSet(recording: makeRecording(id: id), startsMessy: false)

        set.enterLabels(trueReps: 3, isMessy: false)
        try set.save(in: folder.recordings)
        #expect(set.step == .needsLabels)

        set.enterLabels(trueReps: 5, isMessy: false)
        set.enterLabels(trueReps: 6, isMessy: true)
        try set.save(in: folder.recordings)
        #expect(try folder.recordings.labels(for: id).trueReps == 5)
    }

    @Test func savingWithNothingUnsavedDoesNothing() throws {
        let folder = try TestFolder()
        defer { folder.remove() }
        var set = FinishedSet(recording: makeRecording(id: UUID()), startsMessy: false)
        try set.save(in: folder.recordings)
        try set.save(in: folder.recordings)
        #expect(set.step == .needsLabels)

        set.enterLabels(trueReps: 1, isMessy: false)
        try set.save(in: folder.recordings)
        try set.save(in: folder.recordings)
        #expect(set.step == .saved)
    }

    /// Discarding after a failed labels save leaves the recording, which launch cleanup marks as skipped.
    @Test func recordingWithDiscardedLabelsIsSkippedAtLaunch() throws {
        let folder = try TestFolder()
        defer { folder.remove() }
        let id = UUID()
        var set = FinishedSet(recording: makeRecording(id: id), startsMessy: false)
        try set.save(in: folder.recordings)
        set.enterLabels(trueReps: 9, isMessy: false)
        try folder.setWritable(false)
        #expect(throws: (any Error).self) { try set.save(in: folder.recordings) }
        try folder.setWritable(true)

        #expect(folder.recordings.cleanUpAtLaunch().isEmpty)
        #expect(try folder.recordings.labels(for: id) == RecordingLabels(recordingID: id, trueReps: nil, isMessy: false))
    }
}
