# Epoch Lifts: Roadmap

What comes next, and the design decisions proposed for it. Decisions already in effect are in [DESIGN.md](DESIGN.md). A proposed decision moves there, as Accepted, in the pull request that starts building it.

## Versions

| Version | Scope |
|---|---|
| V0.1 | Manual tracking: pick exercises, log sets/reps/weight, history. Rebuilt from an earlier prototype, with tests and an MVVM architecture (ADR-002). |
| V0.2 | Apple Watch motion sensing: auto rep counting, basic range-of-motion (ROM) validation, raw motion recording, replay. |
| V0.2.x | Optional iPhone motion counter (CoreMotion), reusing the Watch detection code. |
| V0.3 | Per-rep feedback and personal ML rep-quality models trained on the developer's own recorded Watch data. |

## Planned features

### V0.2: Apple Watch

- watchOS app `EpochLiftsWatch`: start and stop sets; the count appears after each set (ADR-012). A live count during the set is a later, display-only option.
- `HKWorkoutSession` keeps the app and sensors running when the wrist is lowered.
- Raw motion recording on the Watch, labelled at the gym and transferred to the phone after each set (ADR-022).
- Rep detection in `WorkoutCore`, with regression tests on recorded and synthetic data.
- `ReplayRepCounter` for simulator work and demos without a Watch.
- The Watch's count fills the phone's reps box after each set (ADR-012, ADR-015), and range-of-motion validation.
- Optional: a live raw motion graph.
- The Watch starts with Start/Finish buttons; automatic set start and end is a later option, and button-marked sets become its training data.
- Apple Health export.
- Rest timer on the Watch. Open: avoiding a double alert, and whether Watch Start ends the rest.

### After V0.2

- CSV/JSON export via the share sheet.

Later: exercise search and filter, notes, plate calculator, exercise history charts once styling starts.

### V0.3: Feedback and ML

- Per rep: partial reps compared with usual ROM, tempo ("slow the lowering"), bounce and pause detection, consistency score.
- Per set: velocity loss as a fatigue and reps-in-reserve estimate (velocity-based training).
- Over time: trends.
- Optional: automatic exercise detection.

## Proposed decisions

These continue the numbering of ADR-001 to 011 in DESIGN.md; ADR-018 to ADR-021 are recorded there. The next free number is ADR-023.
