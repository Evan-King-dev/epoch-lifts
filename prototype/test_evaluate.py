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

from adaptive_rep_counter import NoCountReason, RepCount
from evaluate import TUNING_RECORDING_IDS, Counters, load_sets, main, report
from movement_paths import MovementPath
from recording import AXES, SAMPLE_DTYPE


class EvaluateTests(unittest.TestCase):
    """Each test writes its files into a temporary folder that is deleted afterwards."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)

    def add_set(self, exercise="bench-press", reps=8, messy=False, labelled=True,
                recording_id=None, wrist="left", crown="right", name=None):
        """Writes one recording, with `reps=None` meaning the count was skipped. Returns its ID."""
        recording_id = recording_id or uuid.uuid4()
        name = name or str(recording_id).upper()
        header = json.dumps({
            "formatVersion": 1, "recordingID": str(recording_id), "exerciseID": exercise,
            "axes": AXES, "wrist": wrist, "crownSide": crown,
        }).encode()
        samples = np.zeros(3, dtype=SAMPLE_DTYPE).tobytes()
        (self.folder / f"{name}.bin").write_bytes(struct.pack("<I", len(header)) + header + samples)
        if labelled:
            labels = {"formatVersion": 1, "recordingID": str(recording_id), "isMessy": messy}
            if reps is not None:
                labels["trueReps"] = reps
            (self.folder / f"{name}.labels.json").write_text(json.dumps(labels))
        return recording_id

    def report_counting(self, baseline, adaptive=None, show_test=True):
        """The report when each counter always gives the same count, so no real one is needed."""
        adaptive = baseline if adaptive is None else adaptive
        counters = Counters(
            baseline={MovementPath.PRESS: lambda samples: baseline},
            adaptive={path: lambda samples: RepCount(rep_times=(0.0,) * adaptive)
                      for path in (MovementPath.PRESS, MovementPath.ELBOW_BEND,
                                   MovementPath.ARM_RAISE)})
        return report(*load_sets(self.folder), show_test=show_test, counters=counters)

    def assert_row(self, text, *cells):
        """Checks for a line holding exactly these cells, whatever the spacing."""
        rows = [line.split() for line in text.splitlines()]
        self.assertIn(" ".join(cells).split(), rows)

    def test_only_usable_sets_are_kept(self):
        kept = {self.add_set(exercise=exercise)
                for exercise in ("bench-press", "preacher-curl", "cable-lateral-raise")}
        self.add_set(messy=True)
        self.add_set(reps=None)
        self.add_set(exercise="leg-press")
        self.add_set(exercise="lat-pulldown")
        self.add_set(exercise="custom-1")
        self.add_set(exercise=None)
        self.add_set(labelled=False)
        sets, left_out = load_sets(self.folder)
        self.assertEqual({one_set.recording_id for one_set in sets}, kept)
        self.assertEqual(left_out, Counter({
            "messy": 1, "no real count": 1, "no counter for this exercise": 4,
            "labels missing or unreadable": 1,
        }))

    def test_a_count_of_zero_is_a_real_count(self):
        self.add_set(reps=0)
        sets, left_out = load_sets(self.folder)
        self.assertEqual([one_set.real_reps for one_set in sets], [0])
        self.assertEqual(left_out.total(), 0)

    def test_renamed_copy_is_counted_once(self):
        recording_id = self.add_set()
        self.add_set(recording_id=recording_id, name=f"{recording_id} 2")
        sets, left_out = load_sets(self.folder)
        self.assertEqual(len(sets), 1)
        self.assertEqual(left_out, Counter({"duplicate copy": 1}))

    def test_damaged_files_are_reported_and_left_out(self):
        self.add_set()
        self.add_set(name="bad-labels")
        (self.folder / "bad-labels.labels.json").write_text("{")
        (self.folder / "bad-recording.bin").write_bytes(b"\x00")
        warnings = io.StringIO()
        with contextlib.redirect_stderr(warnings):
            sets, left_out = load_sets(self.folder)
        self.assertEqual(len(sets), 1)
        self.assertEqual(left_out, Counter({
            "unreadable recording": 1, "labels missing or unreadable": 1,
        }))
        self.assertIn("bad-recording.bin", warnings.getvalue())
        self.assertIn("bad-labels.labels.json", warnings.getvalue())

    def test_totals_are_per_exercise_and_path(self):
        self.add_set(reps=8)
        self.add_set(reps=9)
        self.add_set(reps=11)
        self.add_set(exercise="machine-shoulder-press", reps=8)
        self.add_set(exercise="preacher-curl", reps=9)
        text = self.report_counting(baseline=8, adaptive=9)
        self.assert_row(text, "bench-press", "3", "1/3 2/3 1.33", "1/3 2/3 1.00")
        self.assert_row(text, "machine-shoulder-press", "1", "1/1 1/1 0.00", "0/1 1/1 1.00")
        self.assert_row(text, "All press", "4", "2/4 3/4 1.00", "1/4 3/4 1.00")
        self.assert_row(text, "All elbow bend", "1", "- - -", "1/1 1/1 0.00")

    def test_over_and_undercounts_do_not_cancel_out(self):
        self.add_set(reps=6)
        self.add_set(reps=10)
        self.assert_row(self.report_counting(8), "All press", "2", "0/2 0/2 2.00", "0/2 0/2 2.00")

    def test_tables_show_both_counts_next_to_the_real_one(self):
        press = self.add_set(reps=10)
        curl = self.add_set(exercise="preacher-curl", reps=8)
        text = self.report_counting(baseline=8, adaptive=11)
        self.assert_row(text, str(press)[:8].upper(), "bench-press", "10", "8 -2", "11 +1")
        self.assert_row(text, str(curl)[:8].upper(), "preacher-curl", "8", "- -", "11 +3")

    def test_no_count_shows_its_reason_and_totals_as_zero_reps(self):
        recording_id = self.add_set(reps=5)
        no_count = RepCount(no_count_reason=NoCountReason.TOO_SHORT)
        counters = Counters(baseline={MovementPath.PRESS: lambda samples: 5},
                            adaptive={MovementPath.PRESS: lambda samples: no_count})
        text = report(*load_sets(self.folder), show_test=True, counters=counters)
        self.assert_row(text, str(recording_id)[:8].upper(), "bench-press", "5", "5 +0",
                        "none -5", "too short")
        self.assert_row(text, "All press", "1", "1/1 1/1 0.00", "0/1 0/1 5.00")

    def test_tuning_and_test_sets_have_separate_totals(self):
        self.add_set(reps=10)
        for recording_id in TUNING_RECORDING_IDS:
            self.add_set(reps=8, recording_id=recording_id)
        tuning_part, test_part = self.report_counting(8).split("Test sets")
        number = len(TUNING_RECORDING_IDS)
        all_exact = f"{number}/{number} {number}/{number} 0.00"
        self.assert_row(tuning_part, "All press", str(number), all_exact, all_exact)
        self.assert_row(test_part, "All press", "1", "0/1 0/1 2.00", "0/1 0/1 2.00")

    def test_test_sets_are_held_back_by_default(self):
        """Only how many there are is printed, never an ID, an exercise or a count."""
        tuning_id = min(TUNING_RECORDING_IDS)
        self.add_set(recording_id=tuning_id)
        test_ids = [self.add_set(reps=17), self.add_set(exercise="preacher-curl", reps=17)]
        text = self.report_counting(8, show_test=False)
        self.assertIn(str(tuning_id)[:8].upper(), text)
        self.assertIn("Test sets held back: 2", text)
        self.assertNotIn("17", text.replace(str(tuning_id)[:8].upper(), ""))
        self.assertNotIn("preacher-curl", text)
        for test_id in test_ids:
            self.assertNotIn(str(test_id)[:8].upper(), text)

    def test_the_test_option_shows_test_sets(self):
        test_id = str(self.add_set())[:8].upper()
        for options, is_shown in (([], False), (["--test"], True)):
            with self.subTest(options=options):
                output = io.StringIO()
                with contextlib.redirect_stdout(output):
                    self.assertEqual(main([str(self.folder), *options]), 0)
                self.assertEqual(test_id in output.getvalue(), is_shown)

    def test_no_sets(self):
        self.assertIn("none", self.report_counting(8))

    def test_other_watch_setups_are_left_out(self):
        kept = self.add_set(wrist="left", crown="right")
        self.add_set(wrist="left", crown="left")
        self.add_set(wrist="right", crown="right")
        self.add_set(wrist="right", crown="left")
        sets, left_out = load_sets(self.folder)
        self.assertEqual([one_set.recording_id for one_set in sets], [kept])
        self.assertEqual(left_out, Counter({"different Watch setup": 3}))


if __name__ == "__main__":
    unittest.main()
