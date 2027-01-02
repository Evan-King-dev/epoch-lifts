"""Checks that the files show_pipeline.py writes agree with the counter, on a made-up recording.

Run from prototype/: uv run python -m unittest
"""

import json
import struct
import tempfile
import unittest
from pathlib import Path

import numpy as np

from adaptive_rep_counter import count_press_reps
from recording import AXES, SAMPLE_DTYPE
from show_pipeline import write_pipeline
from test_adaptive_rep_counter import press_reps, press_set


class PipelineTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.recording = Path(folder.name) / "made-up.bin"
        self.output = Path(folder.name) / "output"
        self.samples = press_set(press_reps(6, 2.0, 4))

    def run_pipeline(self, exercise):
        header = json.dumps({"formatVersion": 1, "exerciseID": exercise, "axes": AXES}).encode()
        self.recording.write_bytes(
            struct.pack("<I", len(header)) + header + self.samples.tobytes())
        write_pipeline(self.recording, self.output)

    def read_csv(self, name, dtype):
        return np.genfromtxt(self.output / name, delimiter=",", names=True, dtype=dtype)

    def test_files_agree_with_the_counter(self):
        self.run_pipeline("bench-press")
        rep_times = count_press_reps(self.samples).rep_times
        self.assertEqual(len(rep_times), 6)

        reps = json.loads((self.output / "5_reps.json").read_text())
        self.assertEqual(tuple(reps["repTimes"]), rep_times)
        self.assertAlmostEqual(reps["repLengthSeconds"], 2.0, delta=0.05)

        decoded = self.read_csv("2_decoded.csv", SAMPLE_DTYPE)
        self.assertEqual(decoded.tobytes(), self.samples.tobytes())

        # Every counted rep must be a peak in the filtered file too.
        filtered = self.read_csv("4_filtered.csv", float)
        signal = filtered["filteredAccelerationX"]
        reps_at = np.flatnonzero(np.isin(filtered["time"].astype("<f4"), rep_times))
        self.assertEqual(len(reps_at), 6)
        self.assertTrue(np.all(signal[reps_at] > signal[reps_at - 1]))
        self.assertTrue(np.all(signal[reps_at] >= signal[reps_at + 1]))

    def test_a_recording_that_is_not_a_press_is_refused(self):
        with self.assertRaisesRegex(ValueError, "not a press: dumbbell-curl"):
            self.run_pipeline("dumbbell-curl")
        self.assertFalse(self.output.exists())


if __name__ == "__main__":
    unittest.main()
