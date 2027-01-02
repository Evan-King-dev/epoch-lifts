# Epoch Lifts: Roadmap

Versions and planned features. Every design decision, proposed or built, is an ADR in [DESIGN.md](DESIGN.md); when building starts, only its status changes.

Manual logging came first so the app was useful from its first release, and typed reps remain the fallback when the Watch can't count. Watch recording and the Python prototype come next, because a rep counter needs real labelled sets and is quicker to work out in Python; only then is it worth porting to Swift and connecting the Watch to the phone. ML rep quality is last because its training samples are the reps the counter finds.

## Versions

| Version | Scope | Status |
|---|---|---|
| V0.1 | Manual tracking: pick exercises, log sets/reps/weight, history. Rebuilt from an earlier prototype, with tests and an MVVM architecture ([ADR-002](DESIGN.md#adr-002-mvvm)). | Done, on TestFlight |
| V0.2 | Apple Watch motion sensing: auto rep counting, basic range-of-motion (ROM) validation, raw motion recording, replay. | In progress: the Watch records and labels sets, and a Python prototype counts the reps |
| V0.2.x | Optional iPhone motion counter (CoreMotion), reusing the Watch detection code. | Optional |
| V0.3 | Per-rep feedback and personal ML rep-quality models trained on the developer's own recorded Watch data. | Planned |

Added since V0.1.0: rest timer and custom exercises (v0.1.1), workout templates (v0.1.2), and exercise history with personal records (v0.1.3).

## Planned features

### V0.2: Apple Watch

- watchOS app `EpochLiftsWatch`: start and stop sets; the count appears after each set ([ADR-012](DESIGN.md#adr-012-rep-detection-on-the-watch-after-the-set)). A live count during the set is a later, display-only option.
- `HKWorkoutSession` keeps the app and sensors running when the wrist is lowered (built).
- Raw motion recording on the Watch, labelled at the gym (built), then transferred to the phone after each set ([ADR-017](DESIGN.md#adr-017-binary-recording-files-with-a-json-header), [ADR-022](DESIGN.md#adr-022-recording-transfer-and-storage)).
- Rep detection in `WorkoutCore`, with regression tests on recorded and synthetic data (Python prototype built; Swift port next) ([ADR-012](DESIGN.md#adr-012-rep-detection-on-the-watch-after-the-set), [ADR-013](DESIGN.md#adr-013-fixture-tests-python-prototype-and-replay-counter)).
- `ReplayRepCounter` for simulator work and demos without a Watch ([ADR-013](DESIGN.md#adr-013-fixture-tests-python-prototype-and-replay-counter)).
- The Watch's count fills the phone's reps box after each set ([ADR-012](DESIGN.md#adr-012-rep-detection-on-the-watch-after-the-set), [ADR-015](DESIGN.md#adr-015-the-phone-owns-workout-history), [ADR-016](DESIGN.md#adr-016-rep-counter-chosen-per-set)), and range-of-motion validation.
- Optional: a live raw motion graph.
- The Watch starts with Start/Finish buttons; automatic set start and end is a later option, and button-marked sets become its training data.
- Apple Health export.
- Rest timer on the Watch. Open: avoiding a double alert, and whether Watch Start ends the rest.

### After V0.2

- CSV/JSON export via the share sheet.

Later: exercise search and filter, notes, plate calculator, exercise history charts once styling starts.

### V0.3: Feedback and ML

- Per rep ([ADR-014](DESIGN.md#adr-014-signal-processing-for-counting-ml-for-quality)): partial reps compared with usual ROM, tempo ("slow the lowering"), bounce and pause detection, consistency score.
- Per set: velocity loss as a fatigue and reps-in-reserve estimate (velocity-based training).
- Over time: trends.
- Optional: automatic exercise detection.
