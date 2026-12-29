"""Compares counted reps with the real count for every usable press set in a folder.

Only reads the folder, including its subfolders. Keep recordings outside the repository, which is
public (ADR-013).

Usage: uv run python evaluate.py <recordings folder>
"""

import sys
import uuid
from collections import Counter
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from recording import read_labels, read_recording
from rep_counter import PRESS_SETTINGS, count_reps, smooth

PRESS_EXERCISE_IDS = {
    "bench-press",
    "incline-bench-press",
    "machine-chest-press",
    "machine-shoulder-press",
}

# (wrist, crown side). PRESS_SETTINGS only fits this one: another setup can flip the sign of X.
WATCH_SETUP = ("left", "right")

# PRESS_SETTINGS was picked by looking at these sets, so they can't show how accurate it is.
TUNING_RECORDING_IDS = {
    uuid.UUID("90371164-E6A8-43D4-9CAE-84A7DF7E1491"),
    uuid.UUID("C2403AC3-A586-4B52-B1B0-A4D00D30C7F3"),
    uuid.UUID("0D164C09-4E86-41EE-B5D7-1C1CCB52DDAD"),
}

# What a damaged or incomplete file can raise; RecordingFormatError and bad JSON are ValueErrors.
READ_ERRORS = (OSError, ValueError, KeyError, TypeError, AttributeError)


@dataclass(frozen=True)
class PressSet:
    """One usable set: a press in WATCH_SETUP with a real count that isn't messy."""

    recording_id: uuid.UUID
    exercise: str
    real_reps: int
    samples: np.ndarray


@dataclass(frozen=True)
class Result:
    """A set's real count next to the counted one."""

    recording_id: uuid.UUID
    exercise: str
    real: int
    counted: int

    @property
    def error(self):
        return self.counted - self.real


def load_press_sets(folder):
    """Returns (sets, left_out): the usable sets, and a Counter of why the others were left out."""
    labels_by_id = _load_labels(folder)
    sets, left_out, seen = [], Counter(), set()

    for path in sorted(Path(folder).rglob("*.bin")):
        try:
            header, samples = read_recording(path)
            recording_id = uuid.UUID(header["recordingID"])
            watch_setup = (header["wrist"], header["crownSide"])
        except READ_ERRORS as error:
            _warn_unreadable(path, error)
            left_out["unreadable recording"] += 1
            continue

        exercise = header.get("exerciseID")
        labels = labels_by_id.get(recording_id)
        if recording_id in seen:
            left_out["duplicate copy"] += 1
        elif watch_setup != WATCH_SETUP:
            left_out["different Watch setup"] += 1
        elif exercise not in PRESS_EXERCISE_IDS:
            left_out["not a press"] += 1
        elif labels is None:
            left_out["labels missing or unreadable"] += 1
        elif labels["isMessy"]:
            left_out["messy"] += 1
        elif labels.get("trueReps") is None:
            left_out["no real count"] += 1
        else:
            sets.append(PressSet(recording_id, exercise, labels["trueReps"], samples))
        seen.add(recording_id)

    return sets, left_out


def _load_labels(folder):
    """Returns labels keyed by the recording ID inside them, since copying can rename a file."""
    labels_by_id = {}
    for path in sorted(Path(folder).rglob("*.labels.json")):
        try:
            labels = read_labels(path)
            labels["isMessy"]  # Required, so labels without it count as unreadable.
            labels_by_id[uuid.UUID(labels["recordingID"])] = labels
        except READ_ERRORS as error:
            _warn_unreadable(path, error)
    return labels_by_id


def _warn_unreadable(path, error):
    print(f"Warning: can't read {path.name}: {error!r}", file=sys.stderr)


def count_press_reps(samples):
    """Counts a recording's reps with the press settings."""
    signal = samples[PRESS_SETTINGS.axis].astype(float)
    return count_reps(smooth(signal, PRESS_SETTINGS.half), PRESS_SETTINGS.dip, PRESS_SETTINGS.spike)


def report(sets, left_out, count=count_press_reps):
    """Returns the printed report. Tuning sets are listed apart and never enter an accuracy total."""
    tuning, test = [], []
    for press_set in sets:
        result = Result(press_set.recording_id, press_set.exercise, press_set.real_reps,
                        count(press_set.samples))
        (tuning if press_set.recording_id in TUNING_RECORDING_IDS else test).append(result)

    lines = ["Test sets"]
    lines += _table(test)
    lines += ["", "Totals by exercise"]
    for exercise in sorted({result.exercise for result in test}):
        lines.append(f"  {exercise}: {_accuracy([r for r in test if r.exercise == exercise])}")
    lines.append(f"  Total: {_accuracy(test)}")

    lines += ["", "Tuning sets (used to pick the settings, not in the totals)"]
    lines += _table(tuning)

    lines += ["", f"Left out: {left_out.total()}"]
    lines += [f"  {reason}: {number}" for reason, number in sorted(left_out.items())]
    return "\n".join(lines)


def _table(results):
    if not results:
        return ["  none"]
    lines = [f"  {'recording':<11}{'exercise':<24}{'real':>6}{'counted':>9}{'error':>7}"]
    for r in sorted(results, key=lambda result: result.exercise):
        short_id = str(r.recording_id).upper()[:8]  # Uppercase, like the file names.
        lines.append(f"  {short_id:<11}{r.exercise:<24}{r.real:>6}{r.counted:>9}{r.error:>+7}")
    return lines


def _accuracy(results):
    if not results:
        return "no sets"
    errors = [abs(result.error) for result in results]
    exact = sum(error == 0 for error in errors)
    within_one = sum(error <= 1 for error in errors)
    return (f"{exact} of {len(errors)} exact, {within_one} of {len(errors)} within one rep, "
            f"mean absolute error {sum(errors) / len(errors):.2f}")


def main(argv):
    if len(argv) != 2:
        print(__doc__.strip().splitlines()[-1])
        return 2
    if not Path(argv[1]).is_dir():
        print(f"Not a folder: {argv[1]}", file=sys.stderr)
        return 2
    print(report(*load_press_sets(argv[1])))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
