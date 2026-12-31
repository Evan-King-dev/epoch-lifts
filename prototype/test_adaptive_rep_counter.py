"""Checks the adaptive rep counters on made-up recordings.

Run from prototype/: uv run python -m unittest
"""

import unittest

import numpy as np

from adaptive_rep_counter import (NoCountReason, count_arm_angle_reps, count_press_reps, low_pass,
                                  repetition_seconds)
from recording import SAMPLE_DTYPE

RATE = 100  # Samples per second, like the Watch.
GRAVITY = 9.81

PRESS_ARM = (-1.0, 0.0, 0.0)  # Gravity direction with the forearm upright.
ARM_AT_SIDE = (0.0, 1.0, 0.0)


def still(seconds):
    return np.zeros(round(seconds * RATE))


def press_reps(count, seconds, height):
    """Each rep is a dip then a spike of `height` m/s^2, starting and ending at zero."""
    time = np.arange(round(count * seconds * RATE)) / RATE
    return -height * np.sin(2 * np.pi * time / seconds)


def arm_swings(count, seconds, low=-8.0, high=8.0):
    """gravityX for reps that start at `low`, reach `high` halfway and come back."""
    time = np.arange(round(count * seconds * RATE)) / RATE
    return low + (high - low) * (1 - np.cos(2 * np.pi * time / seconds)) / 2


def recording(acceleration_x, gravity):
    """Samples with this userAccelerationX, and gravity given as one row of x, y, z per sample."""
    samples = np.zeros(len(acceleration_x), dtype=SAMPLE_DTYPE)
    noise = np.random.default_rng(1).normal(0, 0.05, len(samples))
    samples["time"] = np.arange(len(samples)) / RATE
    samples["userAccelerationX"] = acceleration_x + noise
    for column, axis in enumerate(("gravityX", "gravityY", "gravityZ")):
        samples[axis] = gravity[:, column]
    return samples


def press_recording(*parts):
    """Joins (acceleration, gravity direction) parts into one recording."""
    acceleration = np.concatenate([part for part, _ in parts])
    gravity = np.concatenate([np.tile(np.array(direction) * GRAVITY, (len(part), 1))
                              for part, direction in parts])
    return recording(acceleration, gravity)


def press_set(reps, rest=2.0):
    """A set with the arm in the press position throughout and a pause at each end."""
    return press_recording((still(rest), PRESS_ARM), (reps, PRESS_ARM), (still(rest), PRESS_ARM))


def arm_angle_recording(gravity_x):
    gravity = np.zeros((len(gravity_x), 3))
    gravity[:, 0] = gravity_x
    gravity[:, 1] = np.sqrt(GRAVITY**2 - gravity_x**2)
    return recording(np.zeros(len(gravity_x)), gravity)


class LowPassTests(unittest.TestCase):
    def test_flat_signal_is_unchanged_up_to_the_ends(self):
        np.testing.assert_allclose(low_pass(np.full(300, 9.81), 3.0, RATE), 9.81)

    def test_gain_is_half_at_the_cutoff(self):
        """One pass gives 1/sqrt(2) at the cutoff; running it both ways squares that."""
        time = np.arange(20 * RATE) / RATE
        filtered = low_pass(np.sin(2 * np.pi * 3 * time), 3.0, RATE)
        self.assertAlmostEqual(filtered[500:-500].max(), 0.5, places=2)

    def test_slow_movement_passes_and_fast_shaking_does_not(self):
        time = np.arange(20 * RATE) / RATE
        slow = np.sin(2 * np.pi * 0.3 * time)
        filtered = low_pass(slow + np.sin(2 * np.pi * 20 * time), 3.0, RATE)
        np.testing.assert_allclose(filtered[200:-200], slow[200:-200], atol=0.01)

    def test_peak_is_not_delayed(self):
        time = np.arange(4 * RATE) / RATE
        filtered = low_pass(np.exp(-((time - 2) / 0.2) ** 2), 3.0, RATE)
        self.assertEqual(int(np.argmax(filtered)), 2 * RATE)

    def test_same_result_backwards(self):
        signal = np.random.default_rng(1).normal(size=500)
        np.testing.assert_allclose(low_pass(signal[::-1], 3.0, RATE)[::-1],
                                   low_pass(signal, 3.0, RATE), atol=0.02)

    def test_signal_shorter_than_the_padding(self):
        self.assertEqual(len(low_pass(np.array([1.0, 2.0]), 1.0, RATE)), 2)


class RepetitionTests(unittest.TestCase):
    def test_finds_the_rep_length_and_not_a_multiple_of_it(self):
        length, score = repetition_seconds(press_reps(10, 2.0, 4), RATE)
        self.assertAlmostEqual(length, 2.0, delta=0.05)
        self.assertGreater(score, 0.9)

    def test_flat_signal_has_no_rep_length(self):
        self.assertEqual(repetition_seconds(np.zeros(1000), RATE), (None, 0.0))


class PressTests(unittest.TestCase):
    def assert_count(self, samples, expected):
        result = count_press_reps(samples)
        self.assertIsNone(result.no_count_reason)
        self.assertEqual(len(result.rep_times), expected)

    def assert_no_count(self, samples, reason):
        result = count_press_reps(samples)
        self.assertIsNone(result.rep_times)
        self.assertIs(result.no_count_reason, reason)

    def test_light_and_heavy_sets_count_the_same(self):
        for height in (2, 4, 12):
            with self.subTest(height=height):
                self.assert_count(press_set(press_reps(8, 2.0, height)), 8)

    def test_slow_set(self):
        self.assert_count(press_set(press_reps(6, 5.0, 3)), 6)

    def test_fast_set(self):
        self.assert_count(press_set(press_reps(12, 1.0, 6)), 12)

    def test_reps_that_slow_down(self):
        reps = np.concatenate([press_reps(1, seconds, 4) for seconds in np.linspace(1.8, 2.8, 8)])
        self.assert_count(press_set(reps), 8)

    def test_one_rep(self):
        self.assert_count(press_set(press_reps(1, 2.0, 4)), 1)

    def test_one_rep_between_an_unrack_bump_and_a_tiny_bump(self):
        """The tiny bump must not lower the typical height so far that the unrack bump counts."""
        unrack = press_reps(1, 1.5, 1.8)
        tiny_bump = press_reps(1, 1.5, 0.8)
        self.assert_count(press_set(np.concatenate(
            [unrack, still(1), press_reps(1, 2.0, 6), still(1), tiny_bump])), 1)

    def test_rep_times_are_the_spikes_in_seconds_from_the_start(self):
        result = count_press_reps(press_set(press_reps(5, 2.0, 4), rest=3.0))
        expected = [3 + 2 * rep + 1.5 for rep in range(5)]
        np.testing.assert_allclose(result.rep_times, expected, atol=0.05)

    def test_arm_movement_before_and_after_the_set_is_ignored(self):
        self.assert_count(press_recording(
            (press_reps(3, 1.0, 15), ARM_AT_SIDE),
            (still(2), PRESS_ARM), (press_reps(8, 2.0, 4), PRESS_ARM), (still(2), PRESS_ARM),
            (press_reps(3, 1.0, 15), ARM_AT_SIDE),
        ), 8)

    def test_small_wiggles_between_reps_are_not_counted(self):
        one_rep = np.concatenate([press_reps(1, 2.0, 6), press_reps(1, 0.8, 1.2), still(0.4)])
        self.assert_count(press_set(np.tile(one_rep, 6)), 6)

    def test_still_recording_has_no_count(self):
        self.assert_no_count(press_set(still(10)), NoCountReason.TOO_LITTLE_MOVEMENT)

    def test_small_movement_alone_has_no_count(self):
        self.assert_no_count(press_set(press_reps(8, 2.0, 0.6)), NoCountReason.TOO_LITTLE_MOVEMENT)

    def test_too_short_recordings_have_no_count(self):
        for length in (0, 1, 2, 50, 200):
            with self.subTest(length=length):
                samples = press_set(press_reps(4, 2.0, 4))[:length]
                self.assert_no_count(samples, NoCountReason.TOO_SHORT)

    def test_no_fake_peaks_when_the_signal_is_cut_at_a_high_point(self):
        """The recording starts and ends partway up a spike whose top is never recorded."""
        time = np.arange(round(8 * 2.0 * RATE)) / RATE
        reps = 4 * np.cos(2 * np.pi * time / 2.0)  # Tops at 0, 2, ... 16 s.
        result = count_press_reps(press_recording((reps, PRESS_ARM)))
        # Trimming keeps 0.75 to 15.25 s, so the tops at 2 to 14 s remain.
        np.testing.assert_allclose(result.rep_times, np.arange(2, 15, 2), atol=0.05)


class ArmAngleTests(unittest.TestCase):
    def assert_count(self, gravity_x, expected):
        result = count_arm_angle_reps(arm_angle_recording(gravity_x))
        self.assertIsNone(result.no_count_reason)
        self.assertEqual(len(result.rep_times), expected)

    def assert_no_count(self, gravity_x, reason):
        result = count_arm_angle_reps(arm_angle_recording(gravity_x))
        self.assertIsNone(result.rep_times)
        self.assertIs(result.no_count_reason, reason)

    def test_large_and_small_swings_count_the_same(self):
        for low, high in ((-9, 9), (-8, 2), (1, 8)):
            with self.subTest(low=low, high=high):
                self.assert_count(arm_swings(10, 2.0, low, high), 10)

    def test_slow_set(self):
        self.assert_count(arm_swings(6, 6.0), 6)

    def test_one_rep(self):
        self.assert_count(arm_swings(1, 3.0), 1)

    def test_starting_at_the_top_counts_each_return(self):
        self.assert_count(arm_swings(8, 2.0, low=8, high=-8), 8)

    def test_rep_times_are_the_rises_in_seconds_from_the_start(self):
        rest = np.full(2 * RATE, -8.0)
        result = count_arm_angle_reps(
            arm_angle_recording(np.concatenate([rest, arm_swings(5, 2.0), rest])))
        # 1 - cos passes 0.7 of its range at 0.631 s into a 2 s rep.
        np.testing.assert_allclose(result.rep_times, [2 + 2 * rep + 0.631 for rep in range(5)],
                                   atol=0.05)

    def test_arm_movement_before_and_after_the_set_is_ignored(self):
        """Movement that stays below the reps' own range, such as reaching for the weight."""
        reach = arm_swings(2, 1.5, low=-8, high=-2)
        self.assert_count(np.concatenate([reach, arm_swings(8, 2.0), reach]), 8)

    def test_small_wiggles_at_the_top_and_bottom_are_not_counted(self):
        up = arm_swings(1, 2.0)[:RATE]
        top = arm_swings(2, 0.8, low=8, high=5)
        bottom = arm_swings(2, 0.8, low=-8, high=-5)
        self.assert_count(np.tile(np.concatenate([up, top, up[::-1], bottom]), 6), 6)

    def test_still_recording_has_no_count(self):
        self.assert_no_count(np.full(1000, -8.0), NoCountReason.TOO_LITTLE_MOVEMENT)

    def test_small_movement_alone_has_no_count(self):
        self.assert_no_count(arm_swings(8, 2.0, low=0, high=4), NoCountReason.TOO_LITTLE_MOVEMENT)

    def test_too_short_recordings_have_no_count(self):
        for length in (0, 1, 2, 50):
            with self.subTest(length=length):
                self.assert_no_count(arm_swings(4, 2.0)[:length], NoCountReason.TOO_SHORT)

    def test_no_fake_reps_when_the_recording_is_cut_short(self):
        """It starts at the top and ends at the bottom, so neither end is a rise."""
        self.assert_count(arm_swings(5, 2.0)[RATE:], 4)


if __name__ == "__main__":
    unittest.main()
