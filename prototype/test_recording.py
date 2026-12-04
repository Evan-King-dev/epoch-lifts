"""Checks the Python reader against the golden recording, independently of the Swift code.

Run from prototype/: uv run python -m unittest
"""

import struct
import tempfile
import unittest
from pathlib import Path

import numpy as np

from recording import RecordingFormatError, read_labels, read_recording, same_id

GOLDEN = Path(__file__).parent.parent / "WorkoutCore/Tests/WorkoutCoreTests/Fixtures/recording-v1.bin"

GOLDEN_ROWS = [
    [0, 1.5, -2.25, 0.5, 0, -9.75, 0.25, 3, -0.125, 2],
    [0.01, 0.1, 0.2, -0.3, 1, -9.5, 1.25, 0.75, -1, 0],
    [0.02, -0.0, 9.80665, 0, 0.5, -9.80665, -0.5, -3.5, 0.0625, 1],
]

LABELS_ID = '"recordingID":"0E9F3C2A-5B7D-4E61-8A2C-1D3F5B7A9C0E"'


class GoldenFileTests(unittest.TestCase):
    def test_header(self):
        header, _ = read_recording(GOLDEN)
        self.assertEqual(header["formatVersion"], 1)
        self.assertTrue(same_id(header["recordingID"], "0e9f3c2a-5b7d-4e61-8a2c-1d3f5b7a9c0e"))
        self.assertTrue(same_id(header["setID"], "a1b2c3d4-e5f6-4789-8abc-def012345678"))
        self.assertEqual(header["exerciseID"], "bench-press")
        self.assertEqual(header["startDate"], "2026-12-04T15:30:00.123Z")
        self.assertEqual(header["sampleRateHz"], 100)
        self.assertEqual((header["wrist"], header["crownSide"]), ("left", "right"))
        self.assertEqual(header["watchModel"], "Watch7,1")
        self.assertEqual((header["appVersion"], header["appBuild"]), ("0.2.0", "5"))

    def test_samples_bit_for_bit(self):
        _, samples = read_recording(GOLDEN)
        expected = np.array(GOLDEN_ROWS, dtype="<f4")
        actual = samples.view("<f4").reshape(len(samples), 10)
        self.assertEqual(actual.view("<u4").tolist(), expected.view("<u4").tolist())

    def test_known_bit_patterns(self):
        _, samples = read_recording(GOLDEN)
        self.assertEqual(samples["userAccelerationX"][1:2].view("<u4")[0], 0x3DCCCCCD)
        self.assertTrue(np.signbit(samples["userAccelerationX"][2]))


class FailureTests(unittest.TestCase):
    """Each test writes its files into a temporary folder that is deleted afterwards."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        self.golden = GOLDEN.read_bytes()
        (header_length,) = struct.unpack_from("<I", self.golden)
        self.golden_header = self.golden[4 : 4 + header_length]
        self.golden_samples = self.golden[4 + header_length :]

    def write(self, data, name="file.bin"):
        path = self.folder / name
        path.write_bytes(data)
        return path

    def recording_with_header(self, header):
        return self.write(struct.pack("<I", len(header)) + header + self.golden_samples)

    def golden_header_with_version(self, version):
        return self.golden_header.replace(b'"formatVersion":1', b'"formatVersion":' + version)

    def test_partial_sample(self):
        with self.assertRaises(RecordingFormatError):
            read_recording(self.write(self.golden + b"\x00"))

    def test_header_length_past_end(self):
        with self.assertRaises(RecordingFormatError):
            read_recording(self.write(struct.pack("<I", len(self.golden)) + self.golden[4:]))

    def test_header_length_above_int32_max(self):
        for length in (0x80000000, 0xFFFFFFFF):
            with self.subTest(length=length), self.assertRaises(RecordingFormatError):
                read_recording(self.write(struct.pack("<I", length) + self.golden[4:]))

    def test_rejected_versions(self):
        for version in (b"0", b"-1", b"2", b'"1"', b"1.5", b"true", b"null", b"NaN", b"Infinity"):
            with self.subTest(version=version), self.assertRaises(RecordingFormatError):
                read_recording(self.recording_with_header(self.golden_header_with_version(version)))

    def test_missing_version(self):
        header = self.golden_header.replace(b'"formatVersion":1,', b"")
        with self.assertRaises(RecordingFormatError):
            read_recording(self.recording_with_header(header))

    def test_header_not_an_object(self):
        with self.assertRaises(RecordingFormatError):
            read_recording(self.recording_with_header(b"[1]"))

    def test_header_not_utf8(self):
        with self.assertRaises(RecordingFormatError):
            read_recording(self.recording_with_header(b'{"formatVersion":1,"x":"\xff"}'))

    def test_unknown_header_keys_are_ignored(self):
        header = self.golden_header.replace(b'{"appBuild"', b'{"futureKey":[1],"appBuild"')
        read_header, samples = read_recording(self.recording_with_header(header))
        self.assertEqual(read_header["futureKey"], [1])
        self.assertEqual(len(samples), 3)

    def test_rejected_labels_versions(self):
        for version in ("0", "-1", "2", '"1"', "1.5", "true", "NaN"):
            labels = f'{{"formatVersion":{version},"isMessy":false,{LABELS_ID}}}'
            with self.subTest(version=version), self.assertRaises(RecordingFormatError):
                read_labels(self.write(labels.encode(), "file.labels.json"))

    def test_labels_not_an_object(self):
        with self.assertRaises(RecordingFormatError):
            read_labels(self.write(b'"labels"', "file.labels.json"))

    def test_labels_not_utf8(self):
        with self.assertRaises(RecordingFormatError):
            read_labels(self.write(b'{"formatVersion":1,"x":"\xff"}', "file.labels.json"))

    def test_labels_read(self):
        labels = f'{{"formatVersion":1,"isMessy":true,{LABELS_ID},"trueReps":8}}'
        read = read_labels(self.write(labels.encode(), "file.labels.json"))
        self.assertEqual((read["trueReps"], read["isMessy"]), (8, True))


if __name__ == "__main__":
    unittest.main()
