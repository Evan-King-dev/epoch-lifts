import Foundation

/// Encodes and decodes recording files and their labels (ADR-017, ADR-022). Pure functions on
/// `Data`, with a thin file layer on top.
///
/// A recording file is the header's length as a little-endian `UInt32`, the UTF-8 JSON header,
/// then one row per sample of 10 little-endian `Float32` values: `time`, then `axes` in order.
/// There is no sample count; it follows from the file length.
///
/// The JSON settings are part of the saved format and must not change: sorted keys, compact,
/// unescaped slashes, UUIDs uppercase, and dates as ISO 8601 UTC strings with milliseconds.
public enum RecordingFormat {
    /// The newest recording format version this build reads and the only one it writes.
    public static let currentFormatVersion = 1

    /// The newest labels format version, counted separately from the recording format.
    public static let currentLabelsFormatVersion = 1

    /// The nominal sample rate the Watch asks for.
    public static let sampleRateHz = 100

    /// The longest header the reader accepts, so a damaged length never makes it parse megabytes as JSON.
    public static let maxHeaderLength = 64 * 1024

    /// The sample columns after `time` in version 1, in file order.
    public static let axes: [RecordingAxis] = [
        RecordingAxis(name: "userAccelerationX", unit: "m/s^2"),
        RecordingAxis(name: "userAccelerationY", unit: "m/s^2"),
        RecordingAxis(name: "userAccelerationZ", unit: "m/s^2"),
        RecordingAxis(name: "gravityX", unit: "m/s^2"),
        RecordingAxis(name: "gravityY", unit: "m/s^2"),
        RecordingAxis(name: "gravityZ", unit: "m/s^2"),
        RecordingAxis(name: "rotationRateX", unit: "rad/s"),
        RecordingAxis(name: "rotationRateY", unit: "rad/s"),
        RecordingAxis(name: "rotationRateZ", unit: "rad/s"),
    ]

    /// Values per sample: `time` plus the axes.
    static let valuesPerSample = 1 + axes.count

    /// Bytes per sample row: 4 per `Float32`.
    static let bytesPerSample = valuesPerSample * MemoryLayout<UInt32>.size

    // MARK: Recordings

    /// Returns the bytes of a recording file. Throws `RecordingFormatError.headerTooLarge` if the
    /// header is over `maxHeaderLength`, so every file written can be read back.
    public static func encode(_ recording: Recording) throws -> Data {
        let header = try makeEncoder().encode(recording.header)
        guard header.count <= maxHeaderLength else { throw RecordingFormatError.headerTooLarge }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(4 + header.count + recording.samples.count * bytesPerSample)
        appendLittleEndian(UInt32(header.count), to: &bytes)
        bytes.append(contentsOf: header)
        for sample in recording.samples {
            for value in sample.columns {
                appendLittleEndian(value.bitPattern, to: &bytes)
            }
        }
        return Data(bytes)
    }

    /// Reads a recording file. Throws `RecordingFormatError` for a damaged file or one from a
    /// newer version, and the `DecodingError` for a header that isn't valid JSON or misses a key.
    public static func decode(_ data: Data) throws -> Recording {
        guard data.count >= 4 else { throw RecordingFormatError.corruptHeader }

        // Checked as UInt32 first: `Int` is 32-bit on watchOS (arm64_32), where converting a
        // length above Int32.max would trap.
        let rawHeaderLength = readLittleEndianUInt32(data, at: 0)
        guard rawHeaderLength > 0, rawHeaderLength <= UInt32(maxHeaderLength) else {
            throw RecordingFormatError.corruptHeader
        }
        let headerLength = Int(rawHeaderLength)
        guard headerLength <= data.count - 4 else { throw RecordingFormatError.corruptHeader }

        let headerStart = data.startIndex + 4
        let headerData = data[headerStart..<(headerStart + headerLength)]
        let decoder = makeDecoder()

        let version = try decoder.decode(FormatVersionOnly.self, from: headerData).formatVersion
        guard version >= 1 else { throw RecordingFormatError.corruptHeader }
        guard version <= currentFormatVersion else {
            throw RecordingFormatError.newerFormatVersion(version)
        }

        let header = try decoder.decode(RecordingHeader.self, from: headerData)
        guard header.axes == axes else { throw RecordingFormatError.unexpectedAxes }

        let sampleBytes = data.count - 4 - headerLength
        guard sampleBytes % bytesPerSample == 0 else { throw RecordingFormatError.partialSample }

        var samples: [MotionSample] = []
        samples.reserveCapacity(sampleBytes / bytesPerSample)
        var offset = 4 + headerLength
        for _ in 0..<(sampleBytes / bytesPerSample) {
            var columns: [Float] = []
            columns.reserveCapacity(valuesPerSample)
            for _ in 0..<valuesPerSample {
                columns.append(Float(bitPattern: readLittleEndianUInt32(data, at: offset)))
                offset += 4
            }
            samples.append(MotionSample(columns: columns))
        }

        return Recording(header: header, samples: samples)
    }

    /// Writes a recording file once. Throws if a file is already there: recordings are never
    /// edited or replaced (ADR-017). Creates the folder if needed. See `writeOnce(_:to:)`.
    public static func write(_ recording: Recording, to fileURL: URL) throws {
        try writeOnce(encode(recording), to: fileURL)
    }

    /// Reads a recording file. See `decode(_:)` for the errors.
    public static func read(from fileURL: URL) throws -> Recording {
        try decode(Data(contentsOf: fileURL))
    }

    // MARK: Labels

    /// Returns the bytes of a labels file. A skipped count leaves `trueReps` out.
    public static func encodeLabels(_ labels: RecordingLabels) throws -> Data {
        try makeEncoder().encode(labels)
    }

    /// Reads a labels file. Throws `RecordingFormatError.newerFormatVersion` for a newer file,
    /// `RecordingFormatError.corruptHeader` for a version below 1, and the `DecodingError` for
    /// invalid JSON or a missing key.
    public static func decodeLabels(_ data: Data) throws -> RecordingLabels {
        let decoder = makeDecoder()
        let version = try decoder.decode(FormatVersionOnly.self, from: data).formatVersion
        guard version >= 1 else { throw RecordingFormatError.corruptHeader }
        guard version <= currentLabelsFormatVersion else {
            throw RecordingFormatError.newerFormatVersion(version)
        }
        return try decoder.decode(RecordingLabels.self, from: data)
    }

    /// Writes a labels file once. Throws if a file is already there: labels are never replaced,
    /// so a later write can't overwrite a real count (ADR-022). Creates the folder if needed.
    /// See `writeOnce(_:to:)`.
    public static func writeLabels(_ labels: RecordingLabels, to fileURL: URL) throws {
        try writeOnce(encodeLabels(labels), to: fileURL)
    }

    /// Reads a labels file. See `decodeLabels(_:)` for the errors.
    public static func readLabels(from fileURL: URL) throws -> RecordingLabels {
        try decodeLabels(Data(contentsOf: fileURL))
    }

    // MARK: Writing once

    /// Writes `data` to a new file, never replacing one. Creates the folder if needed.
    ///
    /// Writes a temporary `.<UUID>.tmp` file in the same folder, then moves it into place. The move
    /// refuses to replace an existing file and is a single rename, so a failed write never leaves a
    /// partial file under the real name. A failed write or move removes the temporary file; only
    /// the app dying mid-write can leave one behind, for the Watch's launch cleanup to delete.
    private static func writeOnce(_ data: Data, to fileURL: URL) throws {
        let folder = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let temporaryURL = folder.appending(path: ".\(UUID().uuidString).tmp")
        do {
            try data.write(to: temporaryURL)
            try FileManager.default.moveItem(at: temporaryURL, to: fileURL)
        } catch {
            try? FileManager.default.removeItem(at: temporaryURL)
            throw error
        }
    }

    // MARK: Bytes

    private static func appendLittleEndian(_ value: UInt32, to bytes: inout [UInt8]) {
        withUnsafeBytes(of: value.littleEndian) { bytes.append(contentsOf: $0) }
    }

    /// Reads 4 bytes at `offset` from the start of `data`, which may be a slice not starting at index 0.
    private static func readLittleEndianUInt32(_ data: Data, at offset: Int) -> UInt32 {
        let raw = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
        return UInt32(littleEndian: raw)
    }

    // MARK: JSON

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(dateString(date))
        }
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = date(fromString: text) else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Expected an ISO 8601 UTC date with milliseconds, got \(text)"
                )
            }
            return date
        }
        return decoder
    }

    // MARK: Dates

    /// Formats a date as `2026-12-04T15:30:00.123Z`, rounded to the nearest millisecond.
    ///
    /// Built from a whole number of milliseconds because `Date` holds a `Double`: `.123` may be
    /// stored as `.12299…`, which `ISO8601FormatStyle` with fractional seconds truncates to `.122`.
    static func dateString(_ date: Date) -> String {
        let totalMilliseconds = Int64((date.timeIntervalSince1970 * 1000).rounded())
        let (seconds, milliseconds) = floorDivide(totalMilliseconds, by: 1000)
        let wholeSeconds = Date(timeIntervalSince1970: Double(seconds)).formatted(.iso8601)
        return wholeSeconds.dropLast() + "." + String(format: "%03lld", milliseconds) + "Z"
    }

    /// Parses exactly the form `dateString(_:)` writes, and nothing looser, such as a date
    /// without milliseconds or with another time zone.
    static func date(fromString text: String) -> Date? {
        guard text.utf8.count == 24, text.utf8.allSatisfy({ $0 < 0x80 }) else { return nil }
        // Still checked after: "\r\n" is ASCII but one Character, so 24 bytes can be 23 characters.
        let characters = Array(text)
        guard characters.count == 24, characters[19] == ".", characters[23] == "Z",
              characters[20..<23].allSatisfy({ $0.isASCII && $0.isNumber }),
              let milliseconds = Int64(String(characters[20..<23])),
              let wholeSeconds = try? Date.ISO8601FormatStyle().parse(String(characters[0..<19]) + "Z")
        else { return nil }

        let totalMilliseconds = Int64(wholeSeconds.timeIntervalSince1970) * 1000 + milliseconds
        return Date(timeIntervalSince1970: Double(totalMilliseconds) / 1000)
    }

    /// Integer division that rounds down, so dates before 1970 keep a positive millisecond part.
    private static func floorDivide(_ value: Int64, by divisor: Int64) -> (quotient: Int64, remainder: Int64) {
        let remainder = ((value % divisor) + divisor) % divisor
        return ((value - remainder) / divisor, remainder)
    }
}

/// Decodes only `formatVersion`, so the version is checked before the rest is read.
private struct FormatVersionOnly: Decodable {
    var formatVersion: Int
}
