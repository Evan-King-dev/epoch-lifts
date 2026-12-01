import Foundation

/// A single JSON file with a `formatVersion`, loaded and saved as one value (ADR-008).
///
/// Never use `try?` here or on a call to `load()`: it would turn an unreadable file into "no
/// file", and the next save would replace the saved data. The encoder and decoder settings are
/// part of the saved format and must not change: pretty-printed, sorted keys, and the default
/// date strategy, which saves dates as numbers.
struct VersionedJSONFile<Contents: Codable> {
    let fileURL: URL

    /// The newest `formatVersion` this build can read.
    let currentFormatVersion: Int

    /// Makes the error to throw for a file from a newer version, given that file's version.
    let newerVersionError: (Int) -> any Error

    /// Returns the file's contents, or `nil` only when there is no file.
    /// Throws if the file exists but cannot be read or is from a newer version. Never writes.
    func load() throws -> Contents? {
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else {
            return nil
        }

        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()

        let header = try decoder.decode(VersionedJSONFileHeader.self, from: data)
        guard header.formatVersion <= currentFormatVersion else {
            throw newerVersionError(header.formatVersion)
        }

        return try decoder.decode(Contents.self, from: data)
    }

    /// Writes to a temporary file and then replaces the old one, so a failed save
    /// never leaves a partially written file.
    func save(_ contents: Contents) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(contents)

        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: fileURL, options: .atomic)
    }
}

/// Decodes only `formatVersion`, so the version can be checked before decoding the rest.
private struct VersionedJSONFileHeader: Decodable {
    var formatVersion: Int
}
