"""Reads Epoch Lifts recording files (ADR-017) and their labels (ADR-022).

A recording file is the header's length as a little-endian uint32, the UTF-8 JSON header, then
one row per sample of 10 little-endian float32 values: time, then the header's axes in order.

The reader rejects anything the Swift reader rejects. The recording ID comes from the header,
never the file name, which copying can change (for example "<ID> 2.bin").

Usage: uv run python recording.py <file.bin> [<file.labels.json>]
"""

import json
import struct
import sys
import uuid
from pathlib import Path

import numpy as np

FORMAT_VERSION = 1
LABELS_FORMAT_VERSION = 1
MAX_HEADER_LENGTH = 64 * 1024

AXES = [
    {"name": "userAccelerationX", "unit": "m/s^2"},
    {"name": "userAccelerationY", "unit": "m/s^2"},
    {"name": "userAccelerationZ", "unit": "m/s^2"},
    {"name": "gravityX", "unit": "m/s^2"},
    {"name": "gravityY", "unit": "m/s^2"},
    {"name": "gravityZ", "unit": "m/s^2"},
    {"name": "rotationRateX", "unit": "rad/s"},
    {"name": "rotationRateY", "unit": "rad/s"},
    {"name": "rotationRateZ", "unit": "rad/s"},
]

SAMPLE_DTYPE = np.dtype([("time", "<f4")] + [(axis["name"], "<f4") for axis in AXES])


class RecordingFormatError(ValueError):
    """The file is damaged, from a newer version, or not a recording."""


def read_recording(path):
    """Returns (header, samples): the header as a dict and the samples as a numpy structured
    array, so samples["gravityZ"] is one column. Raises RecordingFormatError or json.JSONDecodeError."""
    data = Path(path).read_bytes()
    if len(data) < 4:
        raise RecordingFormatError("corrupt header: file shorter than the length prefix")

    (header_length,) = struct.unpack_from("<I", data, 0)
    if header_length == 0 or header_length > MAX_HEADER_LENGTH or header_length > len(data) - 4:
        raise RecordingFormatError(f"corrupt header: length {header_length}")

    header = json.loads(data[4 : 4 + header_length].decode("utf-8"))
    version = header["formatVersion"]
    if version < 1:
        raise RecordingFormatError(f"corrupt header: format version {version}")
    if version > FORMAT_VERSION:
        raise RecordingFormatError(f"newer format version {version}; this reader knows {FORMAT_VERSION}")
    if header["axes"] != AXES:
        raise RecordingFormatError("unexpected axes")

    sample_bytes = data[4 + header_length :]
    if len(sample_bytes) % SAMPLE_DTYPE.itemsize != 0:
        raise RecordingFormatError("partial sample: the file was cut short or damaged")

    samples = np.frombuffer(sample_bytes, dtype=SAMPLE_DTYPE)
    return header, samples


def read_labels(path):
    """Returns the labels as a dict. A skipped count has no "trueReps" key (or null)."""
    labels = json.loads(Path(path).read_text(encoding="utf-8"))
    version = labels["formatVersion"]
    if version < 1:
        raise RecordingFormatError(f"corrupt labels: format version {version}")
    if version > LABELS_FORMAT_VERSION:
        raise RecordingFormatError(f"newer labels format version {version}; this reader knows {LABELS_FORMAT_VERSION}")
    return labels


def same_id(a, b):
    """Compares two UUID strings ignoring case: Swift saves uppercase, Python prints lowercase."""
    return uuid.UUID(a) == uuid.UUID(b)


def main(argv):
    if len(argv) not in (2, 3):
        print(__doc__.strip().splitlines()[-1])
        return 2

    header, samples = read_recording(argv[1])
    print(json.dumps(header, indent=2))
    print(f"{len(samples)} samples")
    with np.printoptions(precision=9, suppress=True):
        for row in samples[:5]:
            print(row)

    if len(argv) == 3:
        labels = read_labels(argv[2])
        if not same_id(labels["recordingID"], header["recordingID"]):
            raise RecordingFormatError("labels belong to another recording")
        print(json.dumps(labels, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
