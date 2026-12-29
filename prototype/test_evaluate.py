"""Checks which sets the evaluation uses and how it totals them, with made-up recordings.

Run from prototype/: uv run python -m unittest
"""

import contextlib
import io
import json
import struct
import tempfile
import unittest
import uuid
from collections import Counter
from pathlib import Path

import numpy as np

from evaluate import TUNING_RECORDING_IDS, load_press_sets, report
from recording import AXES, SAMPLE_DTYPE


class EvaluateTests(unittest.TestCase):
    """Each test writes its files into a temporary folder that is deleted afterwards."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)

    def add_set(self, exercise="bench-press", reps=8, messy=False, labelled=True,
                recording_id=None, wrist="left", name=None):
        """Writes one recording, with `reps=None` meaning the count was skipped. Returns its ID."""
        recording_id = recording_id or uuid.uuid4()
        name = name or str(recording_id).upper()
        header = json.dumps({
            "formatVersion": 1, "recordingID": str(recording_id), "exerciseID": exercise,
            "axes": AXES, "wrist": wrist, "crownSide": "right",
        }).encode()
        samples = np.zeros(3, dtype=SAMPLE_DTYPE).tobytes()
        (self.folder / f"{name}.bin").write_bytes(struct.pack("<I", len(header)) + header + samples)
        if labelled:
            labels = {"formatVersion": 1, "recordingID": str(recording_id), "isMessy": messy}
            if reps is not None:
                labels["trueReps"] = reps
            (self.folder / f"{name}.labels.json").write_text(json.dumps(labels))
        return recording_id

    def report_counting(self, reps):
        """The report when every set is counted as `reps`, so the real counter isn't needed."""
        return report(*load_press_sets(self.folder), count=lambda samples: reps)

    def test_only_usable_press_sets_are_kept(self):
        kept = self.add_set()
        self.add_set(messy=True)
        self.add_set(reps=None)
        self.add_set(exercise="leg-press")
        self.add_set(exercise=None)
        self.add_set(labelled=False)
        sets, left_out = load_press_sets(self.folder)
        self.assertEqual([press_set.recording_id for press_set in sets], [kept])
        self.assertEqual(left_out, Counter({
            "messy": 1, "no real count": 1, "not a press": 2, "labels missing or unreadable": 1,
        }))

    def test_a_count_of_zero_is_a_real_count(self):
        self.add_set(reps=0)
        sets, left_out = load_press_sets(self.folder)
        self.assertEqual([press_set.real_reps for press_set in sets], [0])
        self.assertEqual(left_out.total(), 0)

    def test_renamed_copy_is_counted_once(self):
        recording_id = self.add_set()
        self.add_set(recording_id=recording_id, name=f"{recording_id} 2")
        sets, left_out = load_press_sets(self.folder)
        self.assertEqual(len(sets), 1)
        self.assertEqual(left_out, Counter({"duplicate copy": 1}))

    def test_damaged_files_are_reported_and_left_out(self):
        self.add_set()
        self.add_set(name="bad-labels")
        (self.folder / "bad-labels.labels.json").write_text("{")
        (self.folder / "bad-recording.bin").write_bytes(b"\x00")
        warnings = io.StringIO()
        with contextlib.redirect_stderr(warnings):
            sets, left_out = load_press_sets(self.folder)
        self.assertEqual(len(sets), 1)
        self.assertEqual(left_out, Counter({
            "unreadable recording": 1, "labels missing or unreadable": 1,
        }))
        self.assertIn("bad-recording.bin", warnings.getvalue())
        self.assertIn("bad-labels.labels.json", warnings.getvalue())

    def test_totals_are_per_exercise_and_overall(self):
        self.add_set(reps=8)
        self.add_set(reps=10)
        self.add_set(exercise="machine-shoulder-press", reps=8)
        text = self.report_counting(8)
        self.assertIn("  bench-press: 1 of 2\n", text)
        self.assertIn("  machine-shoulder-press: 1 of 1\n", text)
        self.assertIn("  Total: 2 of 3\n", text)
        self.assertRegex(text, r"bench-press +10 +8 +-2\n")

    def test_tuning_sets_are_listed_but_never_in_the_totals(self):
        self.add_set(reps=10)
        for recording_id in TUNING_RECORDING_IDS:
            self.add_set(reps=8, recording_id=recording_id)
        test_part, tuning_part = self.report_counting(8).split("Tuning sets")
        self.assertIn("  bench-press: 0 of 1\n", test_part)
        self.assertIn("  Total: 0 of 1\n", test_part)
        self.assertEqual(tuning_part.count("bench-press"), len(TUNING_RECORDING_IDS))

    def test_mixed_watch_setups_give_a_warning(self):
        self.add_set(wrist="left")
        self.assertNotIn("Warning", self.report_counting(8))
        self.add_set(wrist="right")
        self.assertIn("mixed Watch setups", self.report_counting(8))


if __name__ == "__main__":
    unittest.main()
