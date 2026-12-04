/// Why a recording or labels file could not be read or written. The reader never changes the file.
public enum RecordingFormatError: Error, Equatable {
    /// The file is from a newer format version than this build can read.
    case newerFormatVersion(Int)

    /// The header length is missing, zero, over `RecordingFormat.maxHeaderLength`, or past the end
    /// of the file, or the format version is below 1. Also used for a labels file with a version below 1.
    case corruptHeader

    /// The header's axes are not the ones its format version defines, so the columns can't be trusted.
    case unexpectedAxes

    /// The samples don't divide into whole rows, so the file was cut short or damaged.
    case partialSample

    /// Writing only: the header would be over `RecordingFormat.maxHeaderLength`, so no reader would accept the file.
    case headerTooLarge
}
