# Epoch Lifts

[![CI](https://github.com/Evan-King-dev/epoch-lifts/actions/workflows/ci.yml/badge.svg)](https://github.com/Evan-King-dev/epoch-lifts/actions/workflows/ci.yml)

An iPhone workout tracker I built and train with, and an Apple Watch app that records wrist motion so software can count the reps for me.

<p align="center">
  <img src="docs/images/workout.png" width="200" align="middle" alt="iPhone screen of a workout in progress: a rest timer counting down, and three bench press sets logged under last time's numbers.">
  &nbsp;&nbsp;
  <img src="docs/images/exercise-history.png" width="200" align="middle" alt="iPhone screen of bench press history: personal records, then the sets from each past workout.">
  &nbsp;&nbsp;
  <img src="docs/images/watch-rep-entry.png" width="140" align="middle" alt="Apple Watch screen for entering a set's rep count, with a switch to mark the set as messy.">
</p>

<p align="center"><em>Logging a workout, an exercise's history, and entering the real rep count on the Watch. Sample data.</em></p>

- **In use:** v0.1.3 is on TestFlight, and I log my own workouts with it.
- **Measured:** the rep counter got 7 of 8 unseen bench press sets exactly right, up from 0 of 8 for my first version.
- **Tested:** CI runs more than 500 Swift tests, plus the Python ones, on every pull request.
- **Documented:** [22 design decisions](docs/DESIGN.md), each with its reasoning.

**Stack:** Swift 6, SwiftUI, watchOS, CoreMotion, Python, NumPy, GitHub Actions

## Counting reps from motion

I lose count of my reps, so I wanted the Watch to do it. The Watch app records motion 100 times a second, and a Python prototype counts the reps afterwards.

Here is one reading, the top of rep 1, at each step:

```text
Recorded   ba 1c 8e 41  e0 85 d4 3f ...        40 bytes per reading, 5,637 readings
Decoded    time 17.764 s, acceleration 1.66    numbers, in m/s²
Trimmed    kept: 9.0 s to 52.2 s               4,330 readings left, only the set itself
Filtered   1.66 becomes 2.98                   shaking removed, one smooth peak per rep
Counted    17.76, 20.83, 23.87, ... 50.04 s    11 peaks = 11 reps
```

The same set as a graph:

<p align="center">
  <img src="docs/images/rep-counter.png" width="600" alt="Two charts of one bench press set. The top shows raw acceleration, with the parts before and after the set shaded. The bottom shows the filtered signal with 11 counted peaks numbered.">
</p>

<p align="center"><em>One 11-rep bench press set. Top: what the Watch recorded. Bottom: after filtering, with each counted rep numbered.</em></p>

For a press, the counter:

1. Uses gravity to find when the forearm is in its lifting position, and ignores everything else.
2. Filters out the shaking with a Butterworth low-pass filter, run forwards and backwards so peaks don't shift in time.
3. Uses autocorrelation to work out how long one rep takes in this set.
4. Counts the peaks that are tall enough and far enough apart for this set.

Curls, pushdowns and raises rotate the forearm, so those are counted from its angle instead.

**Results on sets that were not used for tuning:**

| Sets | Counter | Exact | Within one rep |
|---|---|---|---|
| 8 bench press | First version: fixed thresholds | 0 of 8 | 1 of 8 |
| 8 bench press | Current version: adapts to each set | **7 of 8** | **8 of 8** |
| 3 others: curl, pushdown, lateral raise | Current version | 3 of 3 | 3 of 3 |

The first version's fixed thresholds were too high for real lifting. The current one works out its limits from each set, whether it's light or heavy.

This is a small test: one lifter on one day, and the set pictured above was used for tuning. Two known limits: it has only been built for a Watch on the left wrist with the crown on the right, and arm swings that aren't reps can fool the angle counter, which found 3 reps in a curl recording that had none.

Next is porting the counter to Swift so it runs on the Watch. The Python code is in [`prototype/`](prototype/).

## What works today

| | Status |
|---|---|
| Log workouts, edit sets, rest timer, templates, custom exercises, exercise history | On TestFlight (v0.1.3) |
| Record motion on the Watch and label each set with its real rep count | Built, not released yet |
| Count reps from a recording | Python prototype |
| Send recordings from the Watch to the phone | Designed |
| Count reps on the Watch itself | Planned |
| Feedback on each rep, such as tempo and fatigue | Planned |

The screens use standard iOS controls for now. Visual design comes after the planned features work. Versions and plans are in the [roadmap](docs/ROADMAP.md).

## How it fits together

```mermaid
flowchart LR
    WATCH["Watch app<br/>records motion"] --> COUNT["Rep counter<br/>Python for now"]
    COUNT -. "port to Swift" .-> REPS{{"Rep counting<br/>interface"}}
    HAND["Typed in by hand"] --> REPS
    REPS --> VM["ViewModels<br/>screen logic"]
    VM --> VIEWS["Screens"]
    VM --> STORE{{"Storage<br/>interface"}}
    STORE --> FILES[("JSON files")]
```

The dashed line isn't built yet.

### Key design decisions

- **One interface for every source of reps (built).** Typed, Watch and replayed reps all reach the app the same way, so adding the Watch shouldn't change any screens. The trade-off: changing that interface later means changing every source. ([ADR-009](docs/DESIGN.md#adr-009-one-protocol-for-all-rep-sources))
- **A bad file is never overwritten (built).** If saved history is damaged or from a newer version, the app leaves it alone so it can be recovered. The trade-off: new workouts aren't saved until that's fixed. ([ADR-008](docs/DESIGN.md#adr-008-workout-storage-protocol-with-a-json-file))
- **Count after the set, not during it (Python prototype only).** With the whole recording, the filter can look forwards and backwards, which makes reps easier to find. The trade-off: no live count while lifting. ([ADR-012](docs/DESIGN.md#adr-012-rep-detection-on-the-watch-after-the-set))
- **Keep each recording on the Watch until the phone confirms it's saved (designed, transfer not built).** A failed transfer can't lose a set. The trade-off: an extra confirmation step, and recordings take up Watch storage for longer. ([ADR-022](docs/DESIGN.md#adr-022-recording-transfer-and-storage))

### Testing

The models, storage and rules live in `WorkoutCore`, a Swift package both apps share, so most tests run on a Mac without a simulator. Swift writes the recordings and Python reads them, and both are tested against the same reference file, so an accidental format change fails a test.

I used Claude Code to help write the code and tests; the architecture, experiments, reviews and final decisions are mine.

## Run it

You need Xcode 27.2 or later. The minimum iOS version is 17.

```bash
git clone https://github.com/Evan-King-dev/epoch-lifts.git
cd epoch-lifts
open EpochLifts.xcodeproj
```

Press ⌘R to run the app and ⌘U to run its tests. The other tests run from the command line, and the Python ones need [uv](https://docs.astral.sh/uv/):

```bash
(cd WorkoutCore && swift test)
(cd prototype && uv run python -m unittest)
```

| Folder | What's in it |
|---|---|
| `EpochLifts/` | iPhone app: views and ViewModels |
| `EpochLiftsWatch/` | Watch app: records and labels each set |
| `WorkoutCore/` | Shared Swift package: models, storage, rules, recording format |
| `EpochLiftsTests/` | iPhone app tests |
| `prototype/` | Python: recording reader, rep counter and its evaluation |
| `docs/` | Design decisions and roadmap |

## License

© 2027 Evan King. All rights reserved. Code shared for portfolio viewing.
