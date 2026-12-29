"""Counts reps with thresholds that adapt to each set: a prototype for the Swift detector (ADR-013).

Presses are counted from spikes in forearm acceleration, spaced by the set's own rep length.
Elbow bends and arm raises are counted from the forearm's angle, scaled to the set's own range.
rep_counter.py, with fixed thresholds, is the baseline this is compared with.
"""

import math
from dataclasses import dataclass
from enum import Enum

import numpy as np


@dataclass(frozen=True)
class AdaptiveCounterSettings:
    """Every setting of both counters, in seconds or real units so none depends on sample rate."""

    # Both counters
    filter_padding_seconds: float = 2.0  # Edge value repeated at each end before filtering.
    min_rep_seconds: float = 0.8  # Also the shortest signal worth counting.

    # Press: finding the set
    gravity_cutoff_hz: float = 1.0
    max_tilt_degrees: float = 30.0  # From the median gravity direction.
    trim_seconds: float = 0.75  # Cut from each end of the steady stretch.

    # Press: finding the rep length
    press_cutoff_hz: float = 3.0
    max_rep_seconds: float = 6.0
    max_rep_share_of_stretch: float = 0.5
    near_best_score: float = 0.8  # The shortest repeat scoring this share of the best is used.
    min_repetition_score: float = 0.3  # Below this, the set has no clear rep length.

    # Press: picking the peaks
    min_spacing_in_reps: float = 0.6
    min_share_of_typical_peak: float = 0.5  # Typical: median of the 3 tallest.
    fallback_spacing_seconds: float = 1.0  # Used when there is no clear rep length.
    fallback_share_of_tallest_peak: float = 0.5
    min_tallest_peak: float = 1.0  # m/s^2. Lower peaks don't count towards typical either.

    # Elbow bend and arm raise
    angle_cutoff_hz: float = 2.0
    low_percentile: float = 5.0  # Scaled to 0.
    high_percentile: float = 95.0  # Scaled to 1.
    low_level: float = 0.3
    high_level: float = 0.7
    min_gravity_range: float = 5.0  # m/s^2, between the two percentiles.


SETTINGS = AdaptiveCounterSettings()


class NoCountReason(Enum):
    """Why a recording has no count."""

    TOO_SHORT = "too short"
    TOO_LITTLE_MOVEMENT = "too little movement"


@dataclass(frozen=True)
class RepCount:
    """Either the rep times or the reason there is no count; the other one is None."""

    rep_times: tuple[float, ...] | None = None  # Seconds from the start of the recording.
    no_count_reason: NoCountReason | None = None


def count_press_reps(samples, settings=SETTINGS):
    """Counts a press recording. Each rep's time is the top of its acceleration spike."""
    rate = _sample_rate(samples)
    if rate is None:
        return RepCount(no_count_reason=NoCountReason.TOO_SHORT)

    start, end = _steady_stretch(samples, rate, settings)
    if end - start < settings.min_rep_seconds * rate:
        return RepCount(no_count_reason=NoCountReason.TOO_SHORT)

    signal = low_pass(samples["userAccelerationX"][start:end], settings.press_cutoff_hz, rate,
                      settings)
    signal = signal - signal.mean()

    peaks = _local_maxima(signal)
    if len(peaks) == 0 or signal[peaks].max() < settings.min_tallest_peak:
        return RepCount(no_count_reason=NoCountReason.TOO_LITTLE_MOVEMENT)

    rep_seconds, score = repetition_seconds(signal, rate, settings)
    if score >= settings.min_repetition_score:
        kept = _spaced_peaks(signal, peaks, settings.min_spacing_in_reps * rep_seconds * rate)
        # Tiny bumps would drag the typical height down in a set of one or two reps. The tallest
        # peak always passes, so there is at least one to take the median of.
        tall_enough = [peak for peak in kept if signal[peak] >= settings.min_tallest_peak]
        typical_height = np.median(signal[tall_enough[:3]])
        min_height = settings.min_share_of_typical_peak * typical_height
    else:
        kept = _spaced_peaks(signal, peaks, settings.fallback_spacing_seconds * rate)
        min_height = settings.fallback_share_of_tallest_peak * signal[kept[0]]

    reps = sorted(start + peak for peak in kept if signal[peak] >= min_height)
    return RepCount(rep_times=_times(samples, reps))


def count_arm_angle_reps(samples, settings=SETTINGS):
    """Counts an elbow bend or arm raise recording. Each rep's time is its rise past high_level."""
    rate = _sample_rate(samples)
    if rate is None or len(samples) < settings.min_rep_seconds * rate:
        return RepCount(no_count_reason=NoCountReason.TOO_SHORT)

    signal = low_pass(samples["gravityX"], settings.angle_cutoff_hz, rate, settings)
    low, high = np.percentile(signal, [settings.low_percentile, settings.high_percentile])
    if high - low < settings.min_gravity_range:
        return RepCount(no_count_reason=NoCountReason.TOO_LITTLE_MOVEMENT)

    reps = []
    has_been_low = False
    for i, level in enumerate((signal - low) / (high - low)):
        if level < settings.low_level:
            has_been_low = True
        elif level > settings.high_level and has_been_low:
            reps.append(i)
            has_been_low = False
    return RepCount(rep_times=_times(samples, reps))


def low_pass(signal, cutoff_hz, sample_rate, settings=SETTINGS):
    """Returns `signal` without movement faster than `cutoff_hz`, and with no delay.

    A second-order Butterworth filter run forwards, then backwards so the two delays cancel. The
    two passes together halve the signal at the cutoff. Each end is padded with its own value.
    """
    signal = np.asarray(signal, dtype=float)
    padding = round(settings.filter_padding_seconds * sample_rate)
    padded = np.pad(signal, padding, mode="edge")
    forwards = _butterworth_pass(padded, cutoff_hz, sample_rate)
    both_ways = _butterworth_pass(forwards[::-1], cutoff_hz, sample_rate)[::-1]
    return both_ways[padding : padding + len(signal)]


def _butterworth_pass(signal, cutoff_hz, sample_rate):
    """One pass of a second-order Butterworth low-pass, designed with the bilinear transform."""
    k = math.tan(math.pi * cutoff_hz / sample_rate)
    scale = 1 / (1 + math.sqrt(2) * k + k * k)
    b0 = k * k * scale
    b1 = 2 * b0
    b2 = b0
    a1 = 2 * (k * k - 1) * scale
    a2 = (1 - math.sqrt(2) * k + k * k) * scale

    # Start as if the first value had been there forever, so the output doesn't climb from zero.
    state1 = (1 - b0) * signal[0]
    state2 = (b2 - a2) * signal[0]
    result = np.empty(len(signal))
    for i, value in enumerate(signal):
        output = b0 * value + state1
        state1 = b1 * value - a1 * output + state2
        state2 = b2 * value - a2 * output
        result[i] = output
    return result


def repetition_seconds(signal, sample_rate, settings=SETTINGS):
    """Returns (rep length, score): how long `signal` takes to repeat, and how well it does.

    The score is the autocorrelation: how closely the signal matches a copy of itself moved by the
    rep length, from -1 to 1. A copy moved by two or three reps matches about as well, so the
    shortest length that scores close to the best is used. Returns (None, 0.0) if nothing repeats.
    """
    shortest = round(settings.min_rep_seconds * sample_rate)
    longest = min(round(settings.max_rep_seconds * sample_rate),
                  int(settings.max_rep_share_of_stretch * len(signal)))
    if longest < shortest:
        return None, 0.0

    # One extra on each side, so the shortest and longest lengths have neighbours to compare with.
    scores = np.array([_match(signal, shift) for shift in range(shortest - 1, longest + 2)])
    peaks = _local_maxima(scores)
    if len(peaks) == 0 or scores[peaks].max() <= 0:
        return None, 0.0

    good_enough = settings.near_best_score * scores[peaks].max()
    first = next(peak for peak in peaks if scores[peak] >= good_enough)
    return (shortest - 1 + first) / sample_rate, float(scores[peaks].max())


def _match(signal, shift):
    """Correlation of `signal` with itself moved by `shift` samples, over the part they share.

    Dividing by the shared part's own size stops long shifts from scoring low just for sharing less.
    """
    earlier, later = signal[:-shift], signal[shift:]
    size = math.sqrt(np.dot(earlier, earlier) * np.dot(later, later))
    return np.dot(earlier, later) / size if size > 0 else 0.0


def _steady_stretch(samples, sample_rate, settings):
    """Returns (start, end) of the longest time the forearm held its usual direction, trimmed.

    Most of a press recording is the set, so the median direction is the one used for pressing.
    """
    gravity = np.column_stack([low_pass(samples[axis], settings.gravity_cutoff_hz, sample_rate,
                                        settings)
                               for axis in ("gravityX", "gravityY", "gravityZ")])
    usual = np.median(gravity, axis=0)
    sizes = np.linalg.norm(gravity, axis=1) * np.linalg.norm(usual)
    is_steady = gravity @ usual > math.cos(math.radians(settings.max_tilt_degrees)) * sizes

    best_start, best_end, start = 0, 0, None
    for i, steady in enumerate([*is_steady, False]):  # The extra False closes a stretch at the end.
        if steady and start is None:
            start = i
        elif not steady and start is not None:
            if i - start > best_end - best_start:
                best_start, best_end = start, i
            start = None

    trim = round(settings.trim_seconds * sample_rate)
    return best_start + trim, best_end - trim


def _local_maxima(values):
    """Returns the positions higher than both neighbours. The ends never count: their other
    neighbour is unknown. A flat top counts once, at its start."""
    rises = values[1:-1] > values[:-2]
    holds_or_falls = values[1:-1] >= values[2:]
    return np.flatnonzero(rises & holds_or_falls) + 1


def _spaced_peaks(signal, peaks, min_spacing):
    """Returns the peaks to keep, tallest first, skipping any too close to a taller one."""
    kept = []
    for peak in sorted(peaks, key=lambda peak: signal[peak], reverse=True):
        if all(abs(peak - other) >= min_spacing for other in kept):
            kept.append(peak)
    return kept


def _sample_rate(samples):
    """Returns the average samples per second, or None with too few samples to tell."""
    if len(samples) < 2:
        return None
    seconds = float(samples["time"][-1]) - float(samples["time"][0])
    return (len(samples) - 1) / seconds if seconds > 0 else None


def _times(samples, positions):
    return tuple(float(samples["time"][position]) for position in positions)
