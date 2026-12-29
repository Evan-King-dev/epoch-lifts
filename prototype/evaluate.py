"""Compares two rep counters with the real count for every usable set in a folder.

Baseline is rep_counter.py, for presses only. Adaptive is adaptive_rep_counter.py, for every
movement path it has a counter for.

Prints only the tuning sets, unless --test is given. Looking at test sets while picking settings
would turn them into tuning sets, so use --test only once the settings are final.

Only reads the folder, including its subfolders. Keep recordings outside the repository, which is
public (ADR-013).

Usage: uv run python evaluate.py <recordings folder> [--test]
"""

import argparse
import sys
import uuid
from collections import Counter
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from adaptive_rep_counter import RepCount, count_arm_angle_reps, count_press_reps
from movement_paths import MOVEMENT_PATHS, MovementPath
from recording import read_labels, read_recording
from rep_counter import PRESS_SETTINGS, count_reps, smooth

# (wrist, crown side). Both counters only fit this one: another setup can flip the sign of X.
WATCH_SETUP = ("left", "right")

# The settings were picked by looking at these sets, so they can't show how accurate a counter is.
TUNING_RECORDING_IDS = {
    # Baseline: presses.
    uuid.UUID("90371164-E6A8-43D4-9CAE-84A7DF7E1491"),
    uuid.UUID("C2403AC3-A586-4B52-B1B0-A4D00D30C7F3"),
    uuid.UUID("0D164C09-4E86-41EE-B5D7-1C1CCB52DDAD"),
    # Adaptive: presses.
    uuid.UUID("599B35F7-036D-4865-81FD-3188BEFFCE7C"),
    uuid.UUID("63BD23E1-9DAD-480F-A1B1-BA97B9653FF2"),
    uuid.UUID("2BA0B646-C36F-470E-BA71-BB1F6C54AB6B"),
    uuid.UUID("4FA4D0EA-D52B-4CDD-8856-BED4BAD41FE6"),
    uuid.UUID("ACA3BED0-8767-4B0E-8FD5-96F018CDC876"),
    uuid.UUID("70D6340F-B252-4D1D-8A69-760C4C5D573A"),
    uuid.UUID("B7C1F3AD-3BC9-4DAA-9A9B-E5B8F7505279"),
    uuid.UUID("5118B299-375B-4FDE-A7E7-1B264011E01B"),
    # Adaptive: elbow bends.
    uuid.UUID("35CB1895-BE8E-4C93-B5A1-73AB35BA7394"),
    uuid.UUID("D90E90A3-3F7B-4FE7-9E0B-2B81E5A79BC9"),
    uuid.UUID("C9D1BFD7-28C6-4732-941C-9474B31231D8"),
    uuid.UUID("91B59D49-8730-46F3-8EBD-BCFC874A055C"),
    uuid.UUID("433D0983-7128-43FC-A4B7-04CB3EC56B1B"),
    # Adaptive: arm raises.
    uuid.UUID("E9A0F5B9-D07E-4387-A32F-850C063F1F7A"),
    uuid.UUID("3C195EDF-2048-4C67-AA77-CE90A14C14C4"),
}

# What a damaged or incomplete file can raise; RecordingFormatError and bad JSON are ValueErrors.
READ_ERRORS = (OSError, ValueError, KeyError, TypeError, AttributeError)


def count_baseline_press_reps(samples):
    """Counts a press recording with the baseline counter."""
    signal = samples[PRESS_SETTINGS.axis].astype(float)
    return count_reps(smooth(signal, PRESS_SETTINGS.half), PRESS_SETTINGS.dip, PRESS_SETTINGS.spike)


@dataclass(frozen=True)
class Counters:
    """The function each counter uses on each path. A path missing from one isn't covered by it."""

    baseline: dict[MovementPath, Callable[[np.ndarray], int]]
    adaptive: dict[MovementPath, Callable[[np.ndarray], RepCount]]


COUNTERS = Counters(
    baseline={MovementPath.PRESS: count_baseline_press_reps},
    adaptive={
        MovementPath.PRESS: count_press_reps,
        MovementPath.ELBOW_BEND: count_arm_angle_reps,
        MovementPath.ARM_RAISE: count_arm_angle_reps,
    },
)


@dataclass(frozen=True)
class RecordedSet:
    """One usable set: a path with a counter, in WATCH_SETUP, with a real count that isn't messy."""

    recording_id: uuid.UUID
    exercise: str
    real_reps: int
    samples: np.ndarray

    @property
    def path(self):
        return MOVEMENT_PATHS[self.exercise]


@dataclass(frozen=True)
class Result:
    """A set's real count next to what each counter gave."""

    recording_id: uuid.UUID
    exercise: str
    path: MovementPath
    real: int
    baseline: int | None  # None when the baseline doesn't cover the path.
    adaptive: RepCount

    @property
    def baseline_error(self):
        return None if self.baseline is None else self.baseline - self.real

    @property
    def adaptive_error(self):
        """No count is scored as 0 reps, so giving up can't improve the totals."""
        return len(self.adaptive.rep_times or ()) - self.real


def load_sets(folder):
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
        elif MOVEMENT_PATHS.get(exercise) not in COUNTERS.adaptive:
            left_out["no counter for this exercise"] += 1
        elif labels is None:
            left_out["labels missing or unreadable"] += 1
        elif labels["isMessy"]:
            left_out["messy"] += 1
        elif labels.get("trueReps") is None:
            left_out["no real count"] += 1
        else:
            sets.append(RecordedSet(recording_id, exercise, labels["trueReps"], samples))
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


def report(sets, left_out, show_test=False, counters=COUNTERS):
    """Returns the printed report. Tuning and test sets never share a total."""
    tuning = [one_set for one_set in sets if one_set.recording_id in TUNING_RECORDING_IDS]
    test = [one_set for one_set in sets if one_set.recording_id not in TUNING_RECORDING_IDS]

    lines = ["Tuning sets (used to pick the settings, so not a measure of accuracy)"]
    lines += _section(tuning, counters)
    if not show_test:
        lines += ["", f"Test sets held back: {len(test)}"]
        return "\n".join(lines)

    lines += ["", "Test sets"]
    lines += _section(test, counters)
    lines += ["", f"Left out: {left_out.total()}"]
    lines += [f"  {reason}: {number}" for reason, number in sorted(left_out.items())]
    return "\n".join(lines)


def _section(sets, counters):
    """Returns the table of sets, then the totals."""
    if not sets:
        return ["  none"]
    results = [_count(one_set, counters) for one_set in sets]
    return [*_table(results), "", *_totals(results)]


def _count(one_set, counters):
    baseline = counters.baseline.get(one_set.path)
    return Result(
        recording_id=one_set.recording_id,
        exercise=one_set.exercise,
        path=one_set.path,
        real=one_set.real_reps,
        baseline=None if baseline is None else baseline(one_set.samples),
        adaptive=counters.adaptive[one_set.path](one_set.samples),
    )


def _table(results):
    lines = [f"  {'recording':<11}{'exercise':<28}{'real':>4}{'baseline':>12}{'adaptive':>12}"]
    for r in sorted(results, key=lambda result: (result.path.value, result.exercise)):
        short_id = str(r.recording_id).upper()[:8]  # Uppercase, like the file names.
        baseline = "- -" if r.baseline is None else f"{r.baseline} {r.baseline_error:+}"
        if r.adaptive.no_count_reason is None:
            adaptive, reason = f"{len(r.adaptive.rep_times)} {r.adaptive_error:+}", ""
        else:
            adaptive = f"none {r.adaptive_error:+}"
            reason = f"  {r.adaptive.no_count_reason.value}"
        lines.append(f"  {short_id:<11}{r.exercise:<28}{r.real:>4}{baseline:>12}{adaptive:>12}"
                     f"{reason}")
    return lines


def _totals(results):
    """Returns one line per exercise and per path, with each counter's accuracy side by side."""
    lines = [
        f"  {'':<34}{'baseline':^24}{'adaptive':^24}".rstrip(),
        f"  {'totals':<30}{'sets':>4}" + f"{'exact':>8}{'within 1':>10}{'MAE':>6}" * 2,
    ]
    for path in sorted({r.path for r in results}, key=lambda path: path.value):
        on_path = [r for r in results if r.path is path]
        for exercise in sorted({r.exercise for r in on_path}):
            lines.append(_total(exercise, [r for r in on_path if r.exercise == exercise]))
        lines.append(_total(f"All {path.value}", on_path))
    lines.append("  MAE is the mean absolute error, in reps.")
    return lines


def _total(name, results):
    baseline = _accuracy([r.baseline_error for r in results])
    adaptive = _accuracy([r.adaptive_error for r in results])
    return f"  {name:<30}{len(results):>4}{baseline}{adaptive}"


def _accuracy(errors):
    """Returns the exact, within one and mean absolute error cells for one counter."""
    if None in errors:  # The counter doesn't cover this path.
        return f"{'-':>8}{'-':>10}{'-':>6}"
    sizes = [abs(error) for error in errors]
    exact = f"{sum(size == 0 for size in sizes)}/{len(sizes)}"
    within_one = f"{sum(size <= 1 for size in sizes)}/{len(sizes)}"
    return f"{exact:>8}{within_one:>10}{sum(sizes) / len(sizes):>6.2f}"


def main(arguments):
    parser = argparse.ArgumentParser(description="Compares two rep counters with the real count.")
    parser.add_argument("folder", type=Path, help="the recordings folder")
    parser.add_argument("--test", action="store_true",
                        help="also show the test sets; only once the settings are final")
    options = parser.parse_args(arguments)
    if not options.folder.is_dir():
        parser.error(f"not a folder: {options.folder}")
    print(report(*load_sets(options.folder), show_test=options.test))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
