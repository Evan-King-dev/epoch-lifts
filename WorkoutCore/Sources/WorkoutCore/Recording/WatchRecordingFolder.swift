import Foundation

/// The Watch's folder of recordings waiting for the phone to confirm them (ADR-022).
///
/// Each recording is `<ID>.bin` with its labels in `<ID>.labels.json`, named from the recording's
/// own ID. A recording's state comes from its file names alone:
/// - Unlabelled: a `.bin` with no labels file. It exists between Finish and Done or Skip, or after
///   the app dies there until the next launch. It is never sent.
/// - Unconfirmed: a `.bin` with a labels file, ready to send and resent until confirmed.
/// - Confirmed: deleted.
///
/// Only exact uppercase `<UUID>.bin`, `<UUID>.labels.json` and `.<UUID>.tmp` names are recognised;
/// any other file is left alone. Methods are synchronous and do no locking: confirms and labels
/// writes touch different files, and `cleanUpAtLaunch()` runs before either can happen.
public struct WatchRecordingFolder: Sendable {
    /// The folder holding the recordings. Created on the first save.
    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    // MARK: Saving

    /// Writes a recording once, named from `header.recordingID`. Throws if it is already there.
    public func saveRecording(_ recording: Recording) throws {
        try RecordingFormat.write(recording, to: recordingFileURL(for: recording.header.recordingID))
    }

    /// Writes a recording's labels once, named from `labels.recordingID`, which makes it
    /// unconfirmed. Throws `WatchRecordingFolderError.noRecording` if the recording isn't here,
    /// and throws if labels are already there, so a real count is never replaced.
    public func saveLabels(_ labels: RecordingLabels) throws {
        let id = labels.recordingID
        guard FileManager.default.fileExists(atPath: recordingFileURL(for: id).path(percentEncoded: false)) else {
            throw WatchRecordingFolderError.noRecording(id)
        }
        try RecordingFormat.writeLabels(labels, to: labelsFileURL(for: id))
    }

    // MARK: Reading

    /// The IDs of recordings ready to send (both files present), sorted by file name.
    /// A missing folder has none.
    public func unconfirmedRecordingIDs() throws -> [UUID] {
        let files = try recognisedFiles()
        return files.recordings
            .filter { files.labels.contains($0) }
            .sorted { $0.uuidString < $1.uuidString }
    }

    /// Where a recording's `.bin` is, whether or not it exists.
    public func recordingFileURL(for id: UUID) -> URL {
        folder.appending(path: "\(id.uuidString).bin")
    }

    /// Reads a recording's labels. Throws if the file is missing, damaged or from a newer version;
    /// the files are then left as they are, never relabelled.
    public func labels(for id: UUID) throws -> RecordingLabels {
        try RecordingFormat.readLabels(from: labelsFileURL(for: id))
    }

    // MARK: Deleting

    /// Deletes a confirmed recording: the `.bin` first, then its labels. A file already gone is
    /// skipped, so a duplicate confirm does nothing. If the `.bin` can't be deleted, the labels are
    /// kept and the recording is resent later; if only the labels remain, launch cleanup deletes them.
    public func deleteRecording(_ id: UUID) throws {
        try removeIfPresent(recordingFileURL(for: id))
        try removeIfPresent(labelsFileURL(for: id))
    }

    // MARK: Launch cleanup

    /// Run once at launch, before any recording can start and before the phone can confirm one:
    /// 1. deletes `.<UUID>.tmp` files left by a write the app died during,
    /// 2. deletes labels files with no `.bin`, left by a delete the app died during,
    /// 3. gives each unlabelled recording Skip labels (no true reps, not messy), since nothing can
    ///    be mid-labelling at launch. This keeps "a recording never labelled is sent with no true
    ///    reps" while only recordings with both files are ever sent.
    ///
    /// Each file is handled on its own: a failure is returned and the rest carry on. Never deletes
    /// a `.bin`. Returns the errors for the caller to log; empty when everything succeeded.
    public func cleanUpAtLaunch() -> [any Error] {
        let files: RecognisedFiles
        do {
            files = try recognisedFiles()
        } catch {
            return [error]
        }

        var errors: [any Error] = []
        for name in files.temporaryNames {
            do { try removeIfPresent(folder.appending(path: name)) } catch { errors.append(error) }
        }
        for id in files.labels.subtracting(files.recordings) {
            do { try removeIfPresent(labelsFileURL(for: id)) } catch { errors.append(error) }
        }
        for id in files.recordings.subtracting(files.labels) {
            do {
                try saveLabels(RecordingLabels(recordingID: id, trueReps: nil, isMessy: false))
            } catch {
                errors.append(error)
            }
        }
        return errors
    }

    // MARK: File names

    private func labelsFileURL(for id: UUID) -> URL {
        folder.appending(path: "\(id.uuidString).labels.json")
    }

    /// The recognised files in the folder, by kind. Lists hidden files too, so `.tmp` files are found.
    private struct RecognisedFiles {
        var recordings: Set<UUID> = []
        var labels: Set<UUID> = []
        var temporaryNames: [String] = []
    }

    private func recognisedFiles() throws -> RecognisedFiles {
        guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else {
            return RecognisedFiles()
        }
        var files = RecognisedFiles()
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) {
            if let id = Self.uuid(in: name, prefix: "", suffix: ".bin") {
                files.recordings.insert(id)
            } else if let id = Self.uuid(in: name, prefix: "", suffix: ".labels.json") {
                files.labels.insert(id)
            } else if Self.uuid(in: name, prefix: ".", suffix: ".tmp") != nil {
                files.temporaryNames.append(name)
            }
        }
        return files
    }

    /// The UUID in `name` if it is exactly `prefix`, an uppercase UUID, then `suffix`.
    private static func uuid(in name: String, prefix: String, suffix: String) -> UUID? {
        guard name.hasPrefix(prefix), name.hasSuffix(suffix),
              name.count > prefix.count + suffix.count
        else { return nil }
        let text = String(name.dropFirst(prefix.count).dropLast(suffix.count))
        guard let id = UUID(uuidString: text), id.uuidString == text else { return nil }
        return id
    }

    /// Deletes a file, doing nothing if it is already gone.
    private func removeIfPresent(_ url: URL) throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        }
    }
}
