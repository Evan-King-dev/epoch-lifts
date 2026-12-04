import Foundation
import Testing
import WorkoutCore

// MARK: - Test data

/// 2026-12-04T15:30:00Z.
private let startOfTestMinute: Int64 = 1_796_398_200

/// A date `milliseconds` after 2026-12-04T15:30:00Z, made from whole milliseconds so it is exact
/// to the nearest `Double`, like a decoded date.
private func makeDate(milliseconds: Int64) -> Date {
    Date(timeIntervalSince1970: Double(startOfTestMinute * 1000 + milliseconds) / 1000)
}

private func makeHeader(setID: UUID? = UUID(), exerciseID: String? = "bench-press") throws -> RecordingHeader {
    RecordingHeader(
        setID: setID,
        exerciseID: exerciseID,
        startDate: makeDate(milliseconds: 123),
        wrist: .left,
        crownSide: .right,
        watchModel: "Watch7,1",
        appVersion: "0.2.0",
        appBuild: "5"
    )
}

private func makeSample(time: Float, value: Float) -> MotionSample {
    MotionSample(
        time: time,
        userAccelerationX: value, userAccelerationY: value + 1, userAccelerationZ: value + 2,
        gravityX: value + 3, gravityY: value + 4, gravityZ: value + 5,
        rotationRateX: value + 6, rotationRateY: value + 7, rotationRateZ: value + 8
    )
}

/// The sample's ten values in file order, as bit patterns, so -0.0 and NaN compare exactly.
private func bitPatterns(_ sample: MotionSample) -> [UInt32] {
    [
        sample.time,
        sample.userAccelerationX, sample.userAccelerationY, sample.userAccelerationZ,
        sample.gravityX, sample.gravityY, sample.gravityZ,
        sample.rotationRateX, sample.rotationRateY, sample.rotationRateZ,
    ].map(\.bitPattern)
}

/// Builds a file by hand, without the encoder: the length prefix, the header bytes, then `sampleBytes`.
private func makeFile(headerJSON: String, sampleBytes: Data = Data(), headerLength: UInt32? = nil) -> Data {
    let header = Data(headerJSON.utf8)
    let length = headerLength ?? UInt32(header.count)
    var file = Data([UInt8(length & 0xFF), UInt8(length >> 8 & 0xFF), UInt8(length >> 16 & 0xFF), UInt8(length >> 24)])
    file.append(header)
    file.append(sampleBytes)
    return file
}

/// The header bytes of an encoded recording, as a JSON object.
private func headerObject(of file: Data) throws -> [String: Any] {
    let length = Int(file[0]) | Int(file[1]) << 8 | Int(file[2]) << 16 | Int(file[3]) << 24
    let json = try JSONSerialization.jsonObject(with: file.subdata(in: 4..<(4 + length)))
    return try #require(json as? [String: Any])
}

private func headerString(of file: Data) throws -> String {
    let length = Int(file[0]) | Int(file[1]) << 8 | Int(file[2]) << 16 | Int(file[3]) << 24
    return try #require(String(data: file.subdata(in: 4..<(4 + length)), encoding: .utf8))
}

/// A valid header as JSON text, edited by the failure tests.
private func validHeaderJSON(_ recording: Recording? = nil) throws -> String {
    try headerString(of: RecordingFormat.encode(recording ?? Recording(header: makeHeader(), samples: [])))
}

// MARK: - Round trips and saved strings

struct RecordingFormatTests {

    @Test func roundTripKeepsHeaderAndSamples() throws {
        let recording = Recording(
            header: try makeHeader(),
            samples: (0..<250).map { makeSample(time: Float($0) * 0.01, value: Float($0) * 0.37 - 20) }
        )
        let decoded = try RecordingFormat.decode(RecordingFormat.encode(recording))
        #expect(decoded == recording)
    }

    @Test func roundTripWithoutOptionalIDsLeavesTheirKeysOut() throws {
        let recording = Recording(header: try makeHeader(setID: nil, exerciseID: nil), samples: [])
        let file = try RecordingFormat.encode(recording)

        let keys = try headerObject(of: file).keys
        #expect(!keys.contains("setID"))
        #expect(!keys.contains("exerciseID"))
        #expect(try RecordingFormat.decode(file) == recording)
    }

    @Test func emptyRecordingIsValid() throws {
        let recording = Recording(header: try makeHeader(), samples: [])
        #expect(try RecordingFormat.decode(RecordingFormat.encode(recording)).samples.isEmpty)
    }

    /// The keys and strings other tools rely on (ADR-017).
    @Test func headerUsesAgreedKeysAndStrings() throws {
        let header = try makeHeader()
        let file = try RecordingFormat.encode(Recording(header: header, samples: []))
        let object = try headerObject(of: file)

        #expect(Set(object.keys) == [
            "appBuild", "appVersion", "axes", "crownSide", "exerciseID", "formatVersion", "recordingID",
            "sampleRateHz", "setID", "startDate", "watchModel", "wrist",
        ])
        #expect(object["formatVersion"] as? Int == 1)
        #expect(object["sampleRateHz"] as? Int == 100)
        #expect(object["wrist"] as? String == "left")
        #expect(object["crownSide"] as? String == "right")
        #expect(object["recordingID"] as? String == header.recordingID.uuidString)
        #expect(object["startDate"] as? String == "2026-12-04T15:30:00.123Z")

        let axes = try #require(object["axes"] as? [[String: String]])
        #expect(axes.map { $0["name"] } == [
            "userAccelerationX", "userAccelerationY", "userAccelerationZ",
            "gravityX", "gravityY", "gravityZ",
            "rotationRateX", "rotationRateY", "rotationRateZ",
        ])
        #expect(axes.map { $0["unit"] } == Array(repeating: "m/s^2", count: 6) + Array(repeating: "rad/s", count: 3))
    }

    /// Without `.withoutEscapingSlashes`, the unit would be saved as `m\/s^2`.
    @Test func unitSlashIsNotEscaped() throws {
        let text = try headerString(of: RecordingFormat.encode(Recording(header: try makeHeader(), samples: [])))
        #expect(text.contains(#""unit":"m/s^2""#))
    }

    @Test func recordingIDIsUppercaseLikeWorkoutsFile() throws {
        let file = try RecordingFormat.encode(Recording(header: try makeHeader(), samples: []))
        let id = try #require(try headerObject(of: file)["recordingID"] as? String)
        #expect(id == id.uppercased())
    }

    @Test func startDateKeepsMilliseconds() throws {
        let date = makeDate(milliseconds: 987)
        var header = try makeHeader()
        header.startDate = date
        let file = try RecordingFormat.encode(Recording(header: header, samples: []))

        #expect(try headerObject(of: file)["startDate"] as? String == "2026-12-04T15:30:00.987Z")
        #expect(try RecordingFormat.decode(file).header.startDate == date)
    }

    /// A start date between milliseconds comes back within one millisecond.
    @Test func startDateFinerThanMillisecondsIsWithinOneMillisecond() throws {
        var header = try makeHeader()
        header.startDate = makeDate(milliseconds: 123).addingTimeInterval(0.0004567)
        let decoded = try RecordingFormat.decode(RecordingFormat.encode(Recording(header: header, samples: [])))
        #expect(abs(decoded.header.startDate.timeIntervalSince(header.startDate)) < 0.001)
    }

    /// The last case is 24 bytes but 23 characters, since "\r\n" is one `Character`.
    @Test(arguments: [
        "15:30:00Z", "15:30:00.12Z", "15:30:00.1234Z", "15:30:00.123+00:00", "15:30:00.+12Z",
        "15:30:00.\u{0661}\u{0662}\u{0663}Z", #"15:30:00.1\r\nZ"#,
    ])
    func startDateInAnotherFormIsRejected(time: String) throws {
        let json = try validHeaderJSON().replacingOccurrences(of: "15:30:00.123Z", with: time)
        #expect(throws: DecodingError.self) { try RecordingFormat.decode(makeFile(headerJSON: json)) }
    }

    @Test(arguments: [-0.25, -1234.567, -86_400.001])
    func startDateBefore1970RoundTrips(secondsSince1970: Double) throws {
        var header = try makeHeader()
        header.startDate = Date(timeIntervalSince1970: secondsSince1970)
        let decoded = try RecordingFormat.decode(RecordingFormat.encode(Recording(header: header, samples: [])))
        #expect(decoded.header.startDate == header.startDate)
    }

    @Test func startDateBefore1970KeepsAPositiveMillisecondPart() throws {
        var header = try makeHeader()
        header.startDate = Date(timeIntervalSince1970: -0.25)
        let file = try RecordingFormat.encode(Recording(header: header, samples: []))
        #expect(try headerObject(of: file)["startDate"] as? String == "1969-12-31T23:59:59.750Z")
    }

    /// Forward compatibility: a key added by a later build without a version bump is ignored.
    @Test func unknownHeaderKeysAreIgnored() throws {
        let recording = Recording(header: try makeHeader(), samples: [])
        let json = try validHeaderJSON(recording).replacingOccurrences(of: #"{"appBuild""#, with: #"{"futureKey":{"a":[1,2]},"appBuild""#)
        #expect(json.contains("futureKey"))
        #expect(try RecordingFormat.decode(makeFile(headerJSON: json)) == recording)
    }

    /// A header no reader would accept is never written.
    @Test func encodingAnOversizedHeaderThrows() throws {
        var header = try makeHeader()
        header.watchModel = String(repeating: "W", count: RecordingFormat.maxHeaderLength)
        #expect(throws: RecordingFormatError.headerTooLarge) {
            try RecordingFormat.encode(Recording(header: header, samples: []))
        }
    }

    /// The format stores exactly the floats it is given: no unit conversion, no checks.
    @Test func floatsAreStoredBitForBit() throws {
        let odd: [Float] = [-0.0, 0.1, .nan, .infinity, -.infinity, .leastNonzeroMagnitude, .greatestFiniteMagnitude, 9.80665]
        let samples = odd.map { makeSample(time: $0, value: $0) }
        let decoded = try RecordingFormat.decode(RecordingFormat.encode(Recording(header: try makeHeader(), samples: samples)))

        #expect(decoded.samples.map(bitPatterns) == samples.map(bitPatterns))
    }

    /// Each sample is 10 little-endian Float32 values right after the header: time first, then the axes.
    @Test func samplesAreLittleEndianFloat32RowsAfterHeader() throws {
        let sample = makeSample(time: 0.5, value: 1)
        let file = try RecordingFormat.encode(Recording(header: try makeHeader(), samples: [sample]))
        let headerLength = try headerString(of: file).utf8.count

        #expect(file.count == 4 + headerLength + 40)
        let row = Array(file.suffix(40))
        #expect(Array(row[0..<4]) == [0x00, 0x00, 0x00, 0x3F])
        #expect(Array(row[4..<8]) == [0x00, 0x00, 0x80, 0x3F])
        #expect(Array(row[36..<40]) == [0x00, 0x00, 0x10, 0x41])
    }

    /// A slice of a larger `Data` doesn't start at index 0; the reader must not assume it does.
    @Test func decodesADataSlice() throws {
        let recording = Recording(header: try makeHeader(), samples: [makeSample(time: 0, value: 2)])
        let padded = Data([0xAA, 0xBB, 0xCC]) + (try RecordingFormat.encode(recording))
        let slice = padded.dropFirst(3)

        #expect(slice.startIndex == 3)
        #expect(try RecordingFormat.decode(slice) == recording)
    }
}

// MARK: - Reader failures

struct RecordingFormatFailureTests {

    @Test(arguments: [0, 1, 2, 3])
    func tooShortForTheLengthIsCorrupt(byteCount: Int) {
        #expect(throws: RecordingFormatError.corruptHeader) {
            try RecordingFormat.decode(Data(repeating: 1, count: byteCount))
        }
    }

    @Test func zeroHeaderLengthIsCorrupt() {
        #expect(throws: RecordingFormatError.corruptHeader) {
            try RecordingFormat.decode(makeFile(headerJSON: "", sampleBytes: Data(count: 40)))
        }
    }

    /// Lengths above Int32.max would trap if converted to `Int` on watchOS (arm64_32) before the check.
    @Test(arguments: [UInt32(0x8000_0000), UInt32(0xFFFF_FFFF)])
    func headerLengthAboveInt32MaxIsCorrupt(length: UInt32) throws {
        let file = makeFile(headerJSON: try validHeaderJSON(), headerLength: length)
        #expect(throws: RecordingFormatError.corruptHeader) { try RecordingFormat.decode(file) }
    }

    @Test func headerLengthPastTheEndIsCorrupt() throws {
        let json = try validHeaderJSON()
        let file = makeFile(headerJSON: json, headerLength: UInt32(json.utf8.count + 1))
        #expect(throws: RecordingFormatError.corruptHeader) { try RecordingFormat.decode(file) }
    }

    /// The length is checked against the cap before any JSON is read, even when the data is long enough.
    @Test func headerLengthOverTheCapIsCorrupt() {
        let length = RecordingFormat.maxHeaderLength + 1
        let file = makeFile(headerJSON: String(repeating: " ", count: length))
        #expect(throws: RecordingFormatError.corruptHeader) { try RecordingFormat.decode(file) }
    }

    @Test func headerAtTheCapIsAllowed() throws {
        let json = try validHeaderJSON()
        let padded = json + String(repeating: " ", count: RecordingFormat.maxHeaderLength - json.utf8.count)
        #expect(try RecordingFormat.decode(makeFile(headerJSON: padded)).samples.isEmpty)
    }

    @Test func invalidJSONThrowsTheDecodingError() {
        #expect(throws: DecodingError.self) { try RecordingFormat.decode(makeFile(headerJSON: "{not json")) }
    }

    @Test func missingKeyThrowsTheDecodingError() throws {
        let json = try validHeaderJSON().replacingOccurrences(of: #""watchModel":"Watch7,1","#, with: "")
        #expect(throws: DecodingError.self) { try RecordingFormat.decode(makeFile(headerJSON: json)) }
    }

    /// Only `formatVersion` is read first, so a newer file is reported as newer even if the rest has changed.
    @Test func newerFormatVersionIsReportedBeforeTheRestIsRead() {
        let file = makeFile(headerJSON: #"{"formatVersion":2,"somethingNew":true}"#, sampleBytes: Data(count: 7))
        #expect(throws: RecordingFormatError.newerFormatVersion(2)) { try RecordingFormat.decode(file) }
    }

    /// Versions start at 1, so 0 or below means a damaged or foreign file.
    @Test(arguments: [0, -1])
    func formatVersionBelowOneIsCorrupt(version: Int) throws {
        let json = try validHeaderJSON().replacingOccurrences(of: #""formatVersion":1"#, with: #""formatVersion":\#(version)"#)
        #expect(throws: RecordingFormatError.corruptHeader) { try RecordingFormat.decode(makeFile(headerJSON: json)) }
    }

    /// `formatVersion` must be a JSON integer.
    @Test(arguments: [#""1""#, "1.5", "true"])
    func formatVersionOfAnotherTypeThrowsTheDecodingError(version: String) throws {
        let json = try validHeaderJSON().replacingOccurrences(of: #""formatVersion":1"#, with: #""formatVersion":\#(version)"#)
        #expect(throws: DecodingError.self) { try RecordingFormat.decode(makeFile(headerJSON: json)) }
    }

    @Test func axesInAnotherOrderAreRejected() throws {
        let json = try validHeaderJSON()
            .replacingOccurrences(of: "gravityX", with: "TEMP")
            .replacingOccurrences(of: "userAccelerationX", with: "gravityX")
            .replacingOccurrences(of: "TEMP", with: "userAccelerationX")
        #expect(throws: RecordingFormatError.unexpectedAxes) { try RecordingFormat.decode(makeFile(headerJSON: json)) }
    }

    @Test func axisWithAnotherUnitIsRejected() throws {
        let json = try validHeaderJSON().replacingOccurrences(of: "rad/s", with: "deg/s")
        #expect(throws: RecordingFormatError.unexpectedAxes) { try RecordingFormat.decode(makeFile(headerJSON: json)) }
    }

    @Test(arguments: [1, 4, 39, 41])
    func partialLastSampleIsRejected(extraBytes: Int) throws {
        let file = makeFile(headerJSON: try validHeaderJSON(), sampleBytes: Data(count: extraBytes))
        #expect(throws: RecordingFormatError.partialSample) { try RecordingFormat.decode(file) }
    }
}

// MARK: - Files

struct RecordingFileTests {

    @Test func writeThenReadReturnsSameRecording() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let recording = Recording(header: try makeHeader(), samples: [makeSample(time: 0, value: 1)])
        let file = folder.appending(path: "\(recording.header.recordingID.uuidString).bin")

        try RecordingFormat.write(recording, to: file)
        #expect(try RecordingFormat.read(from: file) == recording)
    }

    /// Recordings are written once and never edited (ADR-017).
    @Test func writeNeverReplacesAnExistingFile() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = Recording(header: try makeHeader(), samples: [makeSample(time: 0, value: 1)])
        let file = folder.appending(path: "recording.bin")
        try RecordingFormat.write(first, to: file)

        #expect(throws: (any Error).self) {
            try RecordingFormat.write(Recording(header: try makeHeader(), samples: []), to: file)
        }
        #expect(try RecordingFormat.read(from: file) == first)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) == ["recording.bin"])
    }
}

// MARK: - Golden file

/// The frozen version 1 file in `Fixtures/`. Never regenerate it: a failure here means the format changed.
struct RecordingGoldenFileTests {

    static func goldenRecording() throws -> Recording {
        let header = RecordingHeader(
            recordingID: try #require(UUID(uuidString: "0E9F3C2A-5B7D-4E61-8A2C-1D3F5B7A9C0E")),
            setID: try #require(UUID(uuidString: "A1B2C3D4-E5F6-4789-8ABC-DEF012345678")),
            exerciseID: "bench-press",
            startDate: makeDate(milliseconds: 123),
            wrist: .left,
            crownSide: .right,
            watchModel: "Watch7,1",
            appVersion: "0.2.0",
            appBuild: "5"
        )
        let samples = [
            MotionSample(
                time: 0,
                userAccelerationX: 1.5, userAccelerationY: -2.25, userAccelerationZ: 0.5,
                gravityX: 0, gravityY: -9.75, gravityZ: 0.25,
                rotationRateX: 3, rotationRateY: -0.125, rotationRateZ: 2
            ),
            MotionSample(
                time: 0.01,
                userAccelerationX: 0.1, userAccelerationY: 0.2, userAccelerationZ: -0.3,
                gravityX: 1, gravityY: -9.5, gravityZ: 1.25,
                rotationRateX: 0.75, rotationRateY: -1, rotationRateZ: 0
            ),
            MotionSample(
                time: 0.02,
                userAccelerationX: -0.0, userAccelerationY: 9.80665, userAccelerationZ: 0,
                gravityX: 0.5, gravityY: -9.80665, gravityZ: -0.5,
                rotationRateX: -3.5, rotationRateY: 0.0625, rotationRateZ: 1
            ),
        ]
        return Recording(header: header, samples: samples)
    }

    static func goldenData() throws -> Data {
        let url = try #require(Bundle.module.url(forResource: "recording-v1", withExtension: "bin", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    @Test func decodingGivesTheKnownValues() throws {
        let decoded = try RecordingFormat.decode(Self.goldenData())
        let expected = try Self.goldenRecording()

        #expect(decoded.header == expected.header)
        #expect(decoded.samples.map(bitPatterns) == expected.samples.map(bitPatterns))
    }

    @Test func encodingGivesTheGoldenBytes() throws {
        #expect(try RecordingFormat.encode(Self.goldenRecording()) == Self.goldenData())
    }

    /// Reads the prefix by hand, without the decoder.
    @Test func prefixIsTheHeaderLengthAsLittleEndianUInt32() throws {
        let data = try Self.goldenData()
        let length = Int(data[0]) | Int(data[1]) << 8 | Int(data[2]) << 16 | Int(data[3]) << 24
        let header = String(data: data.subdata(in: 4..<(4 + length)), encoding: .utf8)

        #expect(header?.first == "{")
        #expect(header?.last == "}")
        #expect(data.count == 4 + length + 3 * 40)
    }

    /// A file cut short anywhere but between whole rows is rejected; at a row boundary it reads
    /// the rows before the cut, and right after the header it has zero samples.
    @Test func truncatedAtEveryByteIsRejectedUnlessAtARowBoundary() throws {
        let data = try Self.goldenData()
        let samplesStart = data.count - 3 * 40

        for length in 0..<data.count {
            let truncated = data.prefix(length)
            let afterHeader = length - samplesStart
            if afterHeader >= 0, afterHeader % 40 == 0 {
                #expect(try RecordingFormat.decode(truncated).samples.count == afterHeader / 40)
            } else {
                #expect(throws: RecordingFormatError.self, "length \(length)") { try RecordingFormat.decode(truncated) }
            }
        }
    }

    /// 0.1 isn't exact in binary; the file holds the nearest Float32, 0x3DCCCCCD.
    @Test func inexactValueIsStoredAsTheNearestFloat32() throws {
        let decoded = try RecordingFormat.decode(Self.goldenData())
        #expect(decoded.samples[1].userAccelerationX.bitPattern == 0x3DCC_CCCD)
        #expect(decoded.samples[2].userAccelerationX.sign == .minus)
    }
}
