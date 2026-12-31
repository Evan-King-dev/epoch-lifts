"""Checks that every built-in exercise has a movement path.

Run from prototype/: uv run python -m unittest
"""

import re
import unittest
from pathlib import Path

from movement_paths import MOVEMENT_PATHS, MovementPath

EXERCISE_TYPE_SOURCE = (Path(__file__).parent.parent
                        / "WorkoutCore/Sources/WorkoutCore/Models/ExerciseType.swift")


class MovementPathTests(unittest.TestCase):
    def test_every_built_in_exercise_has_a_path(self):
        """Reads the IDs from the Swift source, so a new exercise without a path fails here."""
        built_in_ids = re.findall(r'ExerciseType\(id: "([^"]+)"', EXERCISE_TYPE_SOURCE.read_text())
        self.assertGreater(len(built_in_ids), 0)
        self.assertEqual(set(MOVEMENT_PATHS), set(built_in_ids))

    def test_exercises_on_each_path(self):
        expected = {
            MovementPath.PRESS: {"bench-press", "incline-bench-press", "machine-chest-press",
                                 "machine-shoulder-press"},
            MovementPath.ELBOW_BEND: {"dumbbell-curl", "preacher-curl", "cable-curl",
                                      "tricep-pushdown", "single-arm-tricep-pushdown", "jm-press"},
            MovementPath.ARM_RAISE: {"cable-lateral-raise"},
            MovementPath.PULL: {"lat-pulldown", "machine-high-row"},
            MovementPath.WHOLE_BODY: {"back-squat", "romanian-deadlift", "calf-raise"},
            MovementPath.UNDECIDED: {"pec-deck"},
            MovementPath.NOT_COUNTABLE: {"leg-press", "leg-extension", "leg-curl"},
        }
        for path in MovementPath:
            with self.subTest(path=path):
                exercises = {name for name, its_path in MOVEMENT_PATHS.items() if its_path is path}
                self.assertEqual(exercises, expected[path])


if __name__ == "__main__":
    unittest.main()
