# Epoch Lifts

[![CI](https://github.com/Evan-King-dev/epoch-lifts/actions/workflows/ci.yml/badge.svg)](https://github.com/Evan-King-dev/epoch-lifts/actions/workflows/ci.yml)

An iPhone workout tracker I built and train with, and an Apple Watch app that records wrist motion so software can count the reps for me.

<!-- DEMO: replace this comment with the demo images once they exist -->

- **In use:** v0.1.3 is on TestFlight, and it's what I log my own workouts with.
- **Tested:** more than 500 Swift unit tests, plus Python tests for the rep counter. CI runs all of them on every pull request.
- **Measured:** the rep counter got 7 of 8 bench press sets exactly right on recordings it wasn't tuned on. My first version got 0 of 8.
- **Documented:** 22 design decisions, with the reasoning behind each and, for most, the alternatives I considered.

**Stack:** Swift 6, SwiftUI, watchOS, CoreMotion, Python, NumPy, GitHub Actions

## Counting reps from motion

I lose count of my reps, so I wanted the Watch to do it. The Watch app records motion 100 times a second during a set, and a Python prototype counts the reps from the recording.

![Two charts of one bench press set. The top shows raw acceleration, with the parts before and after the set shaded. The bottom shows the filtered signal with 11 counted peaks numbered.](docs/images/rep-counter.png)

*One 11-rep bench press set. Top: what the Watch recorded. Bottom: after filtering, with each counted rep numbered.*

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

The first version failed because its thresholds were too high for real lifting. The current one works out its limits from each set, so a light set and a heavy set are judged on their own terms.

This is a small test: one lifter on one day. The set pictured above was used for tuning. The counter runs in Python and isn't in the Watch app yet; the Swift version is next. The code is in [`prototype/`](prototype/).

## Engineering highlights

- **A bad file can't wipe your history.** Saved files are versioned and written atomically. If one is damaged or came from a newer version of the app, it's left untouched and saving turns off for that file only. ([ADR-008](docs/DESIGN.md#adr-008-workout-storage-protocol-with-a-json-file))
- **The app doesn't know where reps come from.** Counting, storage and alerts sit behind interfaces that are passed in, so tests can use fakes, and the Watch counter is designed to plug in without UI changes. ([ADR-009](docs/DESIGN.md#adr-009-one-protocol-for-all-rep-sources))
- **Swift writes the recordings, Python reads them.** They share a documented binary format. Both are tested against the same reference file, so an accidental format change fails a test. ([ADR-017](docs/DESIGN.md#adr-017-binary-recording-files-with-a-json-header))
- **Personal records can't go stale.** They're worked out from saved sets each time, never stored. ([ADR-021](docs/DESIGN.md#adr-021-exercise-stats-are-derived-never-stored))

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
    subgraph Phone["iPhone app"]
        V[Views] --> VM[ViewModels] --> C[WorkoutCore]
        C --> F[(Versioned JSON files)]
    end
    subgraph Watch["Watch app"]
        M[Motion sensors, 100 Hz] --> R[Set recorder] --> B[(Binary recording)]
    end
    B --> P[Python prototype] --> N[Rep count]
    B -. designed .-> Phone
```

- `WorkoutCore` is a shared Swift package with the models, storage and rules. Both apps use it, and its tests run on a Mac without a simulator.
- Dependencies point one way, and the real storage and counter are created in one place.
- Every change goes through a pull request, and `main` only accepts ones that pass CI.

Every design decision is in [docs/DESIGN.md](docs/DESIGN.md).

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
