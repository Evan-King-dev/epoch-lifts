"""Shows what a press recording looks like after each step of the adaptive counter.

Writes one file per step into the output folder, plus pipeline.png, a picture of the whole run:
  1_bytes.txt      the header length, header and first rows as hex, with offsets
  2_decoded.csv    every row as numbers
  3_set_only.csv   the rows in the steady stretch
  4_filtered.csv   time, raw and filtered acceleration for those rows
  5_reps.json      the rep length, its score and the rep times

The files hold real motion data, so keep them out of the public repository (ADR-013).
prototype/pipeline-output/ is ignored by git.

Usage: uv run python show_pipeline.py <file.bin> <output folder>
"""

import csv
import json
import sys
from pathlib import Path

import matplotlib.pyplot as plt
import numpy as np

from adaptive_rep_counter import (SETTINGS, _sample_rate, count_press_reps, low_pass,
                                  repetition_seconds, steady_stretch)
from movement_paths import MOVEMENT_PATHS, MovementPath
from recording import SAMPLE_DTYPE, read_recording

ROWS_AS_HEX = 5
LENGTH_PREFIX_SIZE = 4

INK = "#191919"
QUIET_INK = "#666666"
GRID = "#e7e7e7"
SHADE = "#dedede"
LINE = "#257de0"


def write_pipeline(recording_path, folder):
    """Writes every step's file and the picture, and returns the rep times.

    Raises ValueError, before writing anything, if the recording isn't a press or has no count.
    """
    header, samples = read_recording(recording_path)
    exercise = header.get("exerciseID")
    if MOVEMENT_PATHS.get(exercise) is not MovementPath.PRESS:
        raise ValueError(f"not a press: {exercise}")
    count = count_press_reps(samples)
    if count.rep_times is None:
        raise ValueError(f"no reps to show: {count.no_count_reason.value}")

    # The same steps as count_press_reps, which only returns the final count.
    rate = _sample_rate(samples)
    start, end = steady_stretch(samples, rate, SETTINGS)
    set_only = samples[start:end]
    filtered = low_pass(set_only["userAccelerationX"], SETTINGS.press_cutoff_hz, rate)
    filtered = filtered - filtered.mean()
    rep_seconds, score = repetition_seconds(filtered, rate)

    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "1_bytes.txt").write_text(bytes_as_text(Path(recording_path).read_bytes(), samples))
    _write_csv(folder / "2_decoded.csv", samples.dtype.names, samples)
    _write_csv(folder / "3_set_only.csv", samples.dtype.names, set_only)
    _write_csv(folder / "4_filtered.csv", ("time", "rawAccelerationX", "filteredAccelerationX"),
               zip(set_only["time"], set_only["userAccelerationX"], filtered))
    reps = {"repLengthSeconds": rep_seconds, "repetitionScore": score, "repTimes": count.rep_times}
    (folder / "5_reps.json").write_text(json.dumps(reps, indent=2) + "\n")
    draw(samples, set_only["time"], filtered, count.rep_times, folder / "pipeline.png")
    return count.rep_times


def bytes_as_text(data, samples):
    """Returns the start of the file as hex. `samples` is the same file, already decoded: its size
    gives where the header ends."""
    rows_start = len(data) - samples.nbytes
    lines = ["Offsets are in bytes from the start of the file, in decimal.", "",
             f"Header length: {rows_start - LENGTH_PREFIX_SIZE} (little-endian uint32)",
             f"{0:>8}  {data[:LENGTH_PREFIX_SIZE].hex(' ')}", "",
             "Header (UTF-8 JSON)"]
    for offset in range(LENGTH_PREFIX_SIZE, rows_start, 16):
        chunk = data[offset : min(offset + 16, rows_start)]
        text = "".join(chr(byte) if 32 <= byte < 127 else "." for byte in chunk)
        lines.append(f"{offset:>8}  {chunk.hex(' '):<47}  {text}")

    first_rows = samples[:ROWS_AS_HEX]
    lines += ["", f"First {len(first_rows)} of {len(samples)} rows "
                  f"({SAMPLE_DTYPE.itemsize} bytes each, little-endian float32)"]
    offset = rows_start
    for number, row in enumerate(first_rows):
        lines.append(f"Row {number}")
        for name, value in zip(SAMPLE_DTYPE.names, row):
            lines.append(f"{offset:>8}  {value.tobytes().hex(' ')}  {name} = {value}")
            offset += value.nbytes
    return "\n".join(lines) + "\n"


def draw(samples, set_time, signal, rep_times, path):
    """Saves the raw signal above the filtered one, with the counted peaks numbered.

    Sized for a README: about 830 pixels wide there, so 11 point text stays readable.
    """
    time = samples["time"]
    heights = signal[np.isin(set_time, rep_times)]
    plt.rcParams.update({"font.size": 11, "text.color": INK, "axes.labelcolor": QUIET_INK,
                         "xtick.color": QUIET_INK, "ytick.color": QUIET_INK})
    figure, (raw, filtered) = plt.subplots(2, 1, figsize=(8.3, 5.6), sharex=True,
                                           layout="constrained")
    raw.plot(time, samples["userAccelerationX"], color=LINE, linewidth=0.8)
    raw.set_title("Raw acceleration (shaded: ignored, outside the set)", loc="left", fontsize=12)

    filtered.plot(set_time, signal, color=LINE, linewidth=1.8)
    filtered.plot(rep_times, heights, "o", color=LINE, markersize=8, markeredgecolor="white",
                  markeredgewidth=1.5)
    for number, peak in enumerate(zip(rep_times, heights), start=1):
        filtered.annotate(str(number), peak, xytext=(0, 7), textcoords="offset points",
                          ha="center", fontsize=12, fontweight="bold")
    filtered.set_title(f"Filtered acceleration ({len(rep_times)} reps counted)", loc="left",
                       fontsize=12)
    filtered.margins(y=0.18)  # Room for the numbers above the peaks.
    filtered.set_xlabel("Seconds from the start of the recording")
    filtered.set_xlim(time[0], time[-1])

    for axes in (raw, filtered):
        axes.axvspan(time[0], set_time[0], color=SHADE, linewidth=0, zorder=0)
        axes.axvspan(set_time[-1], time[-1], color=SHADE, linewidth=0, zorder=0)
        axes.set_ylabel("m/s²")
        axes.grid(axis="y", color=GRID, linewidth=0.8)
        axes.set_axisbelow(True)
        axes.spines[["top", "right", "left"]].set_visible(False)
        axes.spines["bottom"].set_color(GRID)
        axes.tick_params(length=0)
    figure.align_ylabels()
    figure.savefig(path, dpi=200)
    plt.close(figure)


def _write_csv(path, names, rows):
    with open(path, "w", newline="") as file:
        writer = csv.writer(file)
        writer.writerow(names)
        writer.writerows(rows)


def main(argv):
    if len(argv) != 3:
        print(__doc__.strip().splitlines()[-1])
        return 2
    try:
        rep_times = write_pipeline(argv[1], argv[2])
    except (OSError, ValueError) as error:
        print(f"Error: {error}", file=sys.stderr)
        return 1
    print(f"{len(rep_times)} reps counted. Files are in {argv[2]}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
