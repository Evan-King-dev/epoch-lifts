import Foundation
import Testing
import WorkoutCore

private let recordingID = UUID(uuidString: "0E9F3C2A-5B7D-4E61-8A2C-1D3F5B7A9C0E")!

struct RecordingLabelsTests {

    @Test func roundTripWithTrueReps() throws {
        let labels = RecordingLabels(recordingID: recordingID, trueReps: 8, isMessy: true)
        #expect(try RecordingFormat.decodeLabels(RecordingFormat.encodeLabels(labels)) == labels)
    }

    @Test func roundTripWithoutTrueReps() throws {
        let labels = RecordingLabels(recordingID: recordingID, trueReps: nil, isMessy: false)
        #expect(try RecordingFormat.decodeLabels(RecordingFormat.encodeLabels(labels)) == labels)
    }

    /// The saved text, pinned: sorted keys, compact, uppercase ID (ADR-022).
    @Test func savedTextIsExact() throws {
        let labels = RecordingLabels(recordingID: recordingID, trueReps: 8, isMessy: false)
        let text = String(decoding: try RecordingFormat.encodeLabels(labels), as: UTF8.self)
        #expect(text == #"{"formatVersion":1,"isMessy":false,"recordingID":"0E9F3C2A-5B7D-4E61-8A2C-1D3F5B7A9C0E","trueReps":8}"#)
    }

    /// Skip leaves the count empty, and the key is left out.
    @Test func skippedCountLeavesTheKeyOut() throws {
        let labels = RecordingLabels(recordingID: recordingID, trueReps: nil, isMessy: false)
        let text = String(decoding: try RecordingFormat.encodeLabels(labels), as: UTF8.self)
        #expect(!text.contains("trueReps"))
    }

    @Test func explicitNullTrueRepsReadsAsNone() throws {
        let text = #"{"formatVersion":1,"isMessy":false,"recordingID":"0E9F3C2A-5B7D-4E61-8A2C-1D3F5B7A9C0E","trueReps":null}"#
        #expect(try RecordingFormat.decodeLabels(Data(text.utf8)).trueReps == nil)
    }

    @Test func newerFormatVersionIsReportedBeforeTheRestIsRead() {
        let text = #"{"formatVersion":2,"somethingNew":true}"#
        #expect(throws: RecordingFormatError.newerFormatVersion(2)) {
            try RecordingFormat.decodeLabels(Data(text.utf8))
        }
    }

    @Test(arguments: [0, -1])
    func formatVersionBelowOneIsCorrupt(version: Int) {
        let text = #"{"formatVersion":\#(version),"isMessy":false,"recordingID":"0E9F3C2A-5B7D-4E61-8A2C-1D3F5B7A9C0E"}"#
        #expect(throws: RecordingFormatError.corruptHeader) {
            try RecordingFormat.decodeLabels(Data(text.utf8))
        }
    }

    @Test(arguments: [#""1""#, "1.5", "true"])
    func formatVersionOfAnotherTypeThrowsTheDecodingError(version: String) {
        let text = #"{"formatVersion":\#(version),"isMessy":false,"recordingID":"0E9F3C2A-5B7D-4E61-8A2C-1D3F5B7A9C0E"}"#
        #expect(throws: DecodingError.self) { try RecordingFormat.decodeLabels(Data(text.utf8)) }
    }

    /// Forward compatibility: a key added by a later build without a version bump is ignored.
    @Test func unknownKeysAreIgnored() throws {
        let text = #"{"formatVersion":1,"futureKey":"x","isMessy":true,"recordingID":"0E9F3C2A-5B7D-4E61-8A2C-1D3F5B7A9C0E","trueReps":5}"#
        #expect(try RecordingFormat.decodeLabels(Data(text.utf8)) == RecordingLabels(recordingID: recordingID, trueReps: 5, isMessy: true))
    }

    @Test func missingKeyThrowsTheDecodingError() {
        let text = #"{"formatVersion":1,"recordingID":"0E9F3C2A-5B7D-4E61-8A2C-1D3F5B7A9C0E"}"#
        #expect(throws: DecodingError.self) { try RecordingFormat.decodeLabels(Data(text.utf8)) }
    }
}

// MARK: - Files

struct RecordingLabelsFileTests {

    @Test func writeThenReadBackGivesSameLabels() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let labels = RecordingLabels(recordingID: recordingID, trueReps: 8, isMessy: true)
        let file = folder.appending(path: "\(recordingID.uuidString).labels.json")

        try RecordingFormat.writeLabels(labels, to: file)
        #expect(try RecordingFormat.readLabels(from: file) == labels)
    }

    /// Labels are written once, like recordings: a second write fails, keeps the first file and
    /// leaves no temporary file behind.
    @Test func writeNeverReplacesAnExistingFile() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = RecordingLabels(recordingID: recordingID, trueReps: 8, isMessy: false)
        let file = folder.appending(path: "labels.json")
        try RecordingFormat.writeLabels(first, to: file)

        #expect(throws: (any Error).self) {
            try RecordingFormat.writeLabels(RecordingLabels(recordingID: recordingID, trueReps: nil, isMessy: true), to: file)
        }
        #expect(try RecordingFormat.readLabels(from: file) == first)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) == ["labels.json"])
    }
}
