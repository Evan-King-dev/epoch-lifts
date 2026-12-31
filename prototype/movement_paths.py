"""Sorts the built-in exercises by how the forearm moves, which decides how reps are counted."""

from enum import Enum


class MovementPath(Enum):
    """How a rep moves the wrist wearing the Watch."""

    # Counted by adaptive_rep_counter.py.
    PRESS = "press"
    ELBOW_BEND = "elbow bend"
    ARM_RAISE = "arm raise"

    # The wrist moves, but no signal has been picked yet.
    PULL = "pull"
    WHOLE_BODY = "whole body"
    UNDECIDED = "undecided"

    # The wrist stays still, so the Watch can't count these.
    NOT_COUNTABLE = "not countable"


# Keyed by ExerciseType ID (WorkoutCore). Custom exercises have no path.
MOVEMENT_PATHS = {
    "bench-press": MovementPath.PRESS,
    "incline-bench-press": MovementPath.PRESS,
    "machine-chest-press": MovementPath.PRESS,
    "machine-shoulder-press": MovementPath.PRESS,
    "dumbbell-curl": MovementPath.ELBOW_BEND,
    "preacher-curl": MovementPath.ELBOW_BEND,
    "cable-curl": MovementPath.ELBOW_BEND,
    "tricep-pushdown": MovementPath.ELBOW_BEND,
    "single-arm-tricep-pushdown": MovementPath.ELBOW_BEND,
    "jm-press": MovementPath.ELBOW_BEND,
    "cable-lateral-raise": MovementPath.ARM_RAISE,
    "lat-pulldown": MovementPath.PULL,
    "machine-high-row": MovementPath.PULL,
    "back-squat": MovementPath.WHOLE_BODY,
    "romanian-deadlift": MovementPath.WHOLE_BODY,
    "calf-raise": MovementPath.WHOLE_BODY,
    "pec-deck": MovementPath.UNDECIDED,
    "leg-press": MovementPath.NOT_COUNTABLE,
    "leg-extension": MovementPath.NOT_COUNTABLE,
    "leg-curl": MovementPath.NOT_COUNTABLE,
}
