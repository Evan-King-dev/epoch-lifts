"""Counts reps in a recorded set: a prototype of the detector that will ship in Swift (ADR-013).

A rep is a dip followed by a spike in acceleration along one axis of the Watch.
"""

from dataclasses import dataclass


@dataclass(frozen=True)
class RepCounterSettings:
    """The axis to read and the thresholds that decide what counts as a rep."""

    axis: str
    half: int  # Readings averaged on each side, so the full window is 2 * half + 1.
    dip: float  # How far below zero the signal must fall, in m/s^2.
    spike: float  # How far above zero it must then rise, in m/s^2.


# Picked by hand from the recordings in TUNING_RECORDING_IDS (evaluate.py).
PRESS_SETTINGS = RepCounterSettings(axis="userAccelerationX", half=7, dip=4.0, spike=5.0)


def smooth(signal, half):
    """Returns the centred moving average of `signal`, the same length as the input.

    Each output averages the reading itself and up to `half` readings on each side. Near the
    edges, only the readings that exist are averaged.
    """
    result = []
    for i in range(len(signal)):
        start = max(0, i - half)
        end = i + half + 1
        window = signal[start:end]
        result.append(sum(window) / len(window))
    return result


def count_reps(signal, dip, spike):
    """Returns the number of reps in an already smoothed `signal`.

    A rep is a fall below -dip followed by a rise above +spike. Each rep needs its own dip, so
    crossing +spike again without a new dip doesn't count. Both thresholds are positive.
    """
    waiting_for_spike = False
    reps = 0
    for value in signal:
        if value < -dip:
            waiting_for_spike = True
        elif value > spike and waiting_for_spike:
            reps += 1
            waiting_for_spike = False
    return reps
