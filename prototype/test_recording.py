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


def write_temporary(data):
    file = tempfile.NamedTemporaryFile(suffix=".bin", delete=False)
    file.write(data)
    file.close()
    return file.name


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
    def setUp(self):
        self.golden = GOLDEN.read_bytes()

    def test_partial_sample(self):
        with self.assertRaises(RecordingFormatError):
            read_recording(write_temporary(self.golden + b"\x00"))

    def test_header_length_past_end(self):
        with self.assertRaises(RecordingFormatError):
            read_recording(write_temporary(struct.pack("<I", len(self.golden)) + self.golden[4:]))

    def test_version_below_one(self):
        for version in (0, -1):
            header = self.golden[4:4 + struct.unpack_from("<I", self.golden)[0]]
            header = header.replace(b'"formatVersion":1', b'"formatVersion":%d' % version)
            with self.assertRaises(RecordingFormatError):
                read_recording(write_temporary(struct.pack("<I", len(header)) + header))

    def test_labels_version_below_one(self):
        labels = b'{"formatVersion":0,"isMessy":false,"recordingID":"0E9F3C2A-5B7D-4E61-8A2C-1D3F5B7A9C0E"}'
        with self.assertRaises(RecordingFormatError):
            read_labels(write_temporary(labels))

    def test_newer_version(self):
        header = b'{"formatVersion":2}'
        with self.assertRaises(RecordingFormatError):
            read_recording(write_temporary(struct.pack("<I", len(header)) + header))


if __name__ == "__main__":
    unittest.main()
