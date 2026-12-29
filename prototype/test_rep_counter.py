"""Checks smoothing and rep counting on small made-up signals.

Run from prototype/: uv run python -m unittest
"""

import unittest

import numpy as np

from rep_counter import count_reps, smooth


class SmoothTests(unittest.TestCase):
    def assert_smooth(self, signal, half, expected):
        actual = smooth(np.array(signal, dtype=float), half)
        self.assertEqual(len(actual), len(expected))
        np.testing.assert_allclose(actual, expected)

    def test_flat_signal_is_unchanged(self):
        self.assert_smooth([2, 2, 2, 2, 2], half=1, expected=[2, 2, 2, 2, 2])

    def test_single_spike_is_spread_over_the_window(self):
        self.assert_smooth([0, 0, 9, 0, 0], half=1, expected=[0, 3, 3, 3, 0])

    def test_edges_average_only_the_readings_that_exist(self):
        self.assert_smooth([3, 0, 0], half=1, expected=[1.5, 1, 0])
        self.assert_smooth([0, 0, 3], half=1, expected=[0, 1, 1.5])

    def test_window_longer_than_the_signal(self):
        self.assert_smooth([3, 0, 0], half=7, expected=[1, 1, 1])


class CountRepsTests(unittest.TestCase):
    def assert_reps(self, signal, expected):
        self.assertEqual(count_reps(np.array(signal, dtype=float), dip=4, spike=5), expected)

    def test_flat_signal(self):
        self.assert_reps([0, 0, 0, 0, 0], expected=0)

    def test_one_clean_rep(self):
        self.assert_reps([0, -3, -6, -3, 0, 4, 8, 4, 0], expected=1)

    def test_two_clean_reps(self):
        self.assert_reps([0, -6, 0, 8, 0, -6, 0, 8, 0], expected=2)

    def test_jittery_spike_crossing_twice_is_one_rep(self):
        self.assert_reps([0, -6, 0, 7, 4, 7, 0], expected=1)

    def test_side_bump_with_no_dip_before_it(self):
        self.assert_reps([0, 4, 8, 4, 0], expected=0)


if __name__ == "__main__":
    unittest.main()
