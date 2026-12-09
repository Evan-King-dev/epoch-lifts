import Foundation
import Testing
import WorkoutCore

// MARK: - Test data

/// A fresh, empty folder in the temporary directory, removed by `removeFolder`.
private func makeFolderURL() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "WatchRecordingFolderTests-\(UUID().uuidString)")
}

private func removeFolder(_ url: URL) {
    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path(percentEncoded: false))
    try? FileManager.default.removeItem(at: url)
}

private func makeRecording(id: UUID = UUID()) -> Recording {
    let header = RecordingHeader(
        recordingID: id,
        setID: nil,
        exerciseID: "bench-press",
        startDate: Date(timeIntervalSince1970: 1_796_398_200),
        wrist: .left,
        crownSide: .right,
        watchModel: "Watch7,1",
        appVersion: "0.2.0",
        appBuild: "6"
    )
    return Recording(header: header, samples: [])
}

private func fileNames(in url: URL) throws -> Set<String> {
    Set(try FileManager.default.contentsOfDirectory(atPath: url.path(percentEncoded: false)))
}

private func writeFile(named name: String, in url: URL, text: String = "x") throws {
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url.appending(path: name))
}

// MARK: - Saving and states

struct WatchRecordingFolderSavingTests {

    @Test func recordingIsNamedFromItsHeaderID() throws {
        let url = makeFolderURL()
        defer { removeFolder(url) }
        let folder = WatchRecordingFolder(folder: url)
        let recording = makeRecording()

        try folder.saveRecording(recording)
        #expect(try fileNames(in: url) == ["\(recording.header.recordingID.uuidString).bin"])
        #expect(try RecordingFormat.read(from: folder.recordingFileURL(for: recording.header.recordingID)) == recording)
    }

    @Test func labelsAreNamedFromTheirRecordingID() throws {
        let url = makeFolderURL()
        defer { removeFolder(url) }
        let folder = WatchRecordingFolder(folder: url)
        let id = UUID()
        try folder.saveRecording(makeRecording(id: id))

        let labels = RecordingLabels(recordingID: id, trueReps: 8, isMessy: false)
        try folder.saveLabels(labels)
        #expect(try fileNames(in: url).contains("\(id.uuidString).labels.json"))
        #expect(try folder.labels(for: id) == labels)
    }

    /// Labels with no recording would be an orphan file, so they are refused and nothing is written.
    @Test func labelsWithoutARecordingAreRefused() throws {
        let url = makeFolderURL()
        defer { removeFolder(url) }
        let folder = WatchRecordingFolder(folder: url)
        let id = UUID()

        #expect(throws: WatchRecordingFolderError.noRecording(id)) {
            try folder.saveLabels(RecordingLabels(recordingID: id, trueReps: 8, isMessy: false))
        }
        #expect(!FileManager.default.fileExists(atPath: url.appending(path: "\(id.uuidString).labels.json").path(percentEncoded: false)))
    }

    /// Labels are written once, so a later write can't replace a real count (ADR-022).
    @Test func labelsAreNeverReplaced() throws {
        let url = makeFolderURL()
        defer { removeFolder(url) }
        let folder = WatchRecordingFolder(folder: url)
        let id = UUID()
        try folder.saveRecording(makeRecording(id: id))
        let first = RecordingLabels(recordingID: id, trueReps: 8, isMessy: false)
        try folder.saveLabels(first)

        #expect(throws: (any Error).self) {
            try folder.saveLabels(RecordingLabels(recordingID: id, trueReps: nil, isMessy: false))
        }
        #expect(try folder.labels(for: id) == first)
    }

    @Test func recordingIsNeverReplaced() throws {
        let url = makeFolderURL()
        defer { removeFolder(url) }
        let folder = WatchRecordingFolder(folder: url)
        let recording = makeRecording()
        try folder.saveRecording(recording)

        #expect(throws: (any Error).self) { try folder.saveRecording(recording) }
    }

    /// Unlabelled (no labels file yet) isn't ready to send; unconfirmed (both files) is.
    @Test func onlyRecordingsWithLabelsAreUnconfirmed() throws {
        let url = makeFolderURL()
        defer { removeFolder(url) }
        let folder = WatchRecordingFolder(folder: url)
        let unlabelled = UUID()
        let labelled = UUID()
        try folder.saveRecording(makeRecording(id: unlabelled))
        try folder.saveRecording(makeRecording(id: labelled))
        try folder.saveLabels(RecordingLabels(recordingID: labelled, trueReps: 5, isMessy: false))

        #expect(try folder.unconfirmedRecordingIDs() == [labelled])
    }

    @Test func unconfirmedRecordingsAreSortedByName() throws {
        let url = makeFolderURL()
        defer { removeFolder(url) }
        let folder = WatchRecordingFolder(folder: url)
        let ids = (0..<5).map { _ in UUID() }
        for id in ids {
            try folder.saveRecording(makeRecording(id: id))
            try folder.saveLabels(RecordingLabels(recordingID: id, trueReps: 1, isMessy: false))
        }

        #expect(try folder.unconfirmedRecordingIDs() == ids.sorted { $0.uuidString < $1.uuidString })
    }

    @Test func missingFolderHasNoUnconfirmedRecordings() throws {
        let folder = WatchRecordingFolder(folder: makeFolderURL())
        #expect(try folder.unconfirmedRecordingIDs().isEmpty)
    }

    @Test func damagedLabelsFileThrows() throws {
        let url = makeFolderURL()
        defer { removeFolder(url) }
        let folder = WatchRecordingFolder(folder: url)
        let id = UUID()
        try folder.saveRecording(makeRecording(id: id))
        try writeFile(named: "\(id.uuidString).labels.json", in: url, text: "{not json")

        #expect(throws: (any Error).self) { try folder.labels(for: id) }
    }
}

// MARK: - Deleting on confirm

struct WatchRecordingFolderDeletingTests {

    @Test func deleteRemovesTheRecordingAndItsLabels() throws {
        let url = makeFolderURL()
        defer { removeFolder(url) }
        let folder = WatchRecordingFolder(folder: url)
        let id = UUID()
        let other = UUID()
        for recordingID in [id, other] {
            try folder.saveRecording(makeRecording(id: recordingID))
            try folder.saveLabels(RecordingLabels(recordingID: recordingID, trueReps: 3, isMessy: false))
        }

        try folder.deleteRecording(id)
        #expect(try fileNames(in: url) == ["\(other.uuidString).bin", "\(other.uuidString).labels.json"])
    }

    /// The `.bin` goes first: if it can't be deleted, the labels stay too, so the recording is
    /// still unconfirmed and is resent rather than turning into an unlabelled recording.
    @Test func labelsStayWhenTheRecordingCannotBeDeleted() throws {
        let url = makeFolderURL()
        defer { removeFolder(url) }
        let folder = WatchRecordingFolder(folder: url)
        let id = UUID()
        // A `.bin` that can't be removed: a folder holding a locked folder with a file in it.
        let locked = url.appending(path: "\(id.uuidString).bin/locked")
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: locked.appending(path: "file"))
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path(percentEncoded: false))
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path(percentEncoded: false)) }
        try folder.saveLabels(RecordingLabels(recordingID: id, trueReps: 3, isMessy: false))

        #expect(throws: (any Error).self) { try folder.deleteRecording(id) }
        #expect(try fileNames(in: url).contains("\(id.uuidString).labels.json"))
    }

    /// A confirm for a recording the Watch no longer has (a duplicate confirm) does nothing.
    @Test func deletingAnUnknownIDDoesNothing() throws {
        let url = makeFolderURL()
        defer { removeFolder(url) }
        let folder = WatchRecordingFolder(folder: url)
        let kept = makeRecording()
        try folder.saveRecording(kept)

        try folder.deleteRecording(UUID())
        #expect(try fileNames(in: url) == ["\(kept.header.recordingID.uuidString).bin"])
    }

    @Test func deletingInAMissingFolderDoesNothing() throws {
        try WatchRecordingFolder(folder: makeFolderURL()).deleteRecording(UUID())
    }
}

// MARK: - Launch cleanup

struct WatchRecordingFolderCleanupTests {

    /// Temporary files and orphan labels are deleted, then every unlabelled recording gets Skip
    /// labels, so after launch each `.bin` has a labels file and nothing else is left over.
    @Test func cleanupRemovesLeftoversThenLabelsUnlabelledRecordingsAsSkipped() throws {
        let url = makeFolderURL()
        defer { removeFolder(url) }
        let folder = WatchRecordingFolder(folder: url)
        let unlabelled = UUID()
        let labelled = UUID()
        let orphan = UUID()
        try folder.saveRecording(makeRecording(id: unlabelled))
        try folder.saveRecording(makeRecording(id: labelled))
        let realLabels = RecordingLabels(recordingID: labelled, trueReps: 8, isMessy: true)
        try folder.saveLabels(realLabels)
        try writeFile(named: "\(orphan.uuidString).labels.json", in: url)
        try writeFile(named: ".\(UUID().uuidString).tmp", in: url)

        let errors = folder.cleanUpAtLaunch()

        #expect(errors.isEmpty)
        #expect(try fileNames(in: url) == [
            "\(unlabelled.uuidString).bin", "\(unlabelled.uuidString).labels.json",
            "\(labelled.uuidString).bin", "\(labelled.uuidString).labels.json",
        ])
        #expect(try folder.labels(for: unlabelled) == RecordingLabels(recordingID: unlabelled, trueReps: nil, isMessy: false))
        #expect(try folder.labels(for: labelled) == realLabels)
        #expect(Set(try folder.unconfirmedRecordingIDs()) == [unlabelled, labelled])
    }

    /// Files the folder doesn't recognise are never deleted, including hidden ones and names in
    /// the wrong case: a later format may own them.
    @Test func cleanupLeavesUnrecognisedFilesAlone() throws {
        let url = makeFolderURL()
        defer { removeFolder(url) }
        let folder = WatchRecordingFolder(folder: url)
        let lower = UUID().uuidString.lowercased()
        let unrecognised: Set<String> = [
            ".DS_Store",
            "notes.txt",
            "recording.bin",
            "\(lower).bin",
            "\(lower).labels.json",
            ".\(lower).tmp",
            "\(UUID().uuidString).tmp",
            ".\(UUID().uuidString).tmp.old",
            "\(UUID().uuidString).bin.json",
            "\(UUID().uuidString) 2.bin",
        ]
        for name in unrecognised {
            try writeFile(named: name, in: url)
        }

        let errors = folder.cleanUpAtLaunch()

        #expect(errors.isEmpty)
        #expect(try fileNames(in: url) == unrecognised)
        #expect(try folder.unconfirmedRecordingIDs().isEmpty)
    }

    /// A failure on one file is reported and the rest carry on; a `.bin` is never deleted.
    @Test func cleanupReportsFailuresAndNeverDeletesARecording() throws {
        let url = makeFolderURL()
        defer { removeFolder(url) }
        let folder = WatchRecordingFolder(folder: url)
        let unlabelled = UUID()
        try folder.saveRecording(makeRecording(id: unlabelled))
        try writeFile(named: ".\(UUID().uuidString).tmp", in: url)
        let before = try fileNames(in: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: url.path(percentEncoded: false))

        let errors = folder.cleanUpAtLaunch()

        #expect(errors.count == 2)
        #expect(try fileNames(in: url) == before)
    }

    @Test func cleanupOfAMissingFolderDoesNothing() {
        let url = makeFolderURL()
        #expect(WatchRecordingFolder(folder: url).cleanUpAtLaunch().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
    }
}
