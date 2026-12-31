# Epoch Lifts

[![CI](https://github.com/Evan-King-dev/epoch-lifts/actions/workflows/ci.yml/badge.svg)](https://github.com/Evan-King-dev/epoch-lifts/actions/workflows/ci.yml)

A workout tracker for iPhone, built solo as a portfolio project and used for real training. The released version (v0.1.3, on TestFlight) logs workouts on the device, with versioned storage that protects saved data across releases, interface-based design and CI on every pull request. Next is Apple Watch rep counting from motion data, then per-rep feedback from small on-device ML models.

## Why this project

This started as a portfolio project, but it's also the app I train with, so its bugs and missing features show up at the gym before anyone else sees them. Typing in every rep gets tedious, and a lot of people stop logging because of it. I want the Watch to count reps and the motion data to say something useful about each one. I'm also using it to practise engineering that course projects rarely need: keeping user data safe across releases, designing for parts that don't exist yet, syncing two devices that are often out of reach of each other, and turning noisy sensor data into tested code.

## Features

Working now (v0.1.3 on TestFlight):
- Manual workout logging: exercises, sets, reps, weight, history
- Edit a saved set's weight and reps
- Rest timer that starts when a set is saved
- Custom exercises: create, rename, archive and restore
- Workout templates: create one from scratch or from a past workout, start a workout from it, edit or delete it, set rest per exercise
- Exercise history: past sessions, "last time" while logging, heaviest set and most reps

Next, V0.2 (Apple Watch):
- Raw motion recording on the Watch, labelled with the real rep count after each set (built, not in a release yet)
- Sending recordings to the phone, and replay for testing and ML datasets
- Rep counting from wrist motion (Python prototype built, [results below](#counting-reps-from-motion); not in the Watch app yet)
- Range-of-motion validation, so partial reps don't count

Later:
- CSV/JSON export (after V0.2)
- Per-rep feedback: tempo, consistency, velocity loss as a fatigue measure (V0.3)
- Personal ML rep-quality models trained on the developer's own motion data (V0.3)

The UI is deliberately unstyled (standard `Form`, `List` and `Button`) until every functional feature planned for v1 is built.

Versions and planned features are in [docs/ROADMAP.md](docs/ROADMAP.md).

## Counting reps from motion

The Watch app records a set's motion, and a Python prototype counts the reps from the recording. It cuts off the movement before and after the set, filters out the shaking, works out how long one rep takes, then counts the peaks that are tall enough and far enough apart for that set.

![Two charts of one bench press set. The top shows raw acceleration, with the parts before and after the set shaded. The bottom shows the filtered signal with 11 counted peaks numbered.](docs/images/rep-counter.png)

*An 11-rep bench press set, counted correctly. This set was used for tuning, so it shows how the counter works, not how accurate it is.*

Results on sets that were not used for tuning:

| Sets | Counter | Exact | Within one rep |
|---|---|---|---|
| 8 bench press | First version, fixed thresholds | 0 of 8 | 1 of 8 |
| 8 bench press | Adapts to each set | 7 of 8 | 8 of 8 |
| 3 others: curl, pushdown, lateral raise | Adapts to each set | 3 of 3 | 3 of 3 |

This is a small test: one lifter on one day. The counter runs in Python on a Mac and isn't in the Watch app yet; the Swift version is next.

## Design decisions

Each decision is an ADR in [docs/DESIGN.md](docs/DESIGN.md), with the alternatives considered and the trade-offs accepted.

Built:
- Interface-based design and dependency injection. Rep counting, storage and rest alerts sit behind interfaces (`RepCountingService`, `WorkoutStorage`, `RestAlert`) that are passed in through initializers and wired in one composition root. Manual counting uses `RepCountingService` today, and the Watch and replay counters will plug into the same interface with no UI changes (ADR-009).
- Schema versioning and data integrity. Each saved JSON file carries a `formatVersion`. A corrupt file, or one written by a newer version, is rejected and left untouched, and saving turns off for that file only, so a bad read never overwrites saved history. Writes are atomic. Each of the three files has `corruptFileThrowsAndIsLeftUnchanged`, `newerFormatVersionThrowsAndIsLeftUnchanged` and `failedSaveLeavesOldFileUnchanged` tests (ADR-008).
- Derived data instead of caches. Personal records and exercise history are computed from saved sets each time they are shown, so an edit or delete can't leave a stale record (`recordsUpdateAfterAnEdit`, `recordsAndSessionsUpdateAfterADelete`; ADR-021).
- A documented binary format for sensor recordings: a length-prefixed JSON header, then little-endian Float32 samples. The reader rejects damaged files and files from newer versions rather than guessing. A committed golden file with known bit patterns fails a test on any accidental format change, and a separate Python reader checks the same file independently of the Swift code. The Watch app records these files during a set (ADR-017).
- A rep counter prototyped in Python before it is written in Swift. Sets used to pick the settings are kept apart from the sets used to measure accuracy, and the evaluation script hides the second group by default. The prototype's tests run in CI (ADR-013).

Designed, not built yet (V0.2):
- Reliable delivery between two devices. The Watch keeps each set and recording until the phone confirms it is saved, and resends otherwise (at-least-once delivery). Resends are idempotent: the phone ignores set IDs it has already received and never overwrites a saved recording. Messages carry a type and a version, and an unrecognised message is never confirmed, so the Watch keeps the data until the phone app is updated (ADR-015, ADR-022).

Planned (V0.2):
- The rep detector in Swift, ported from the Python prototype and checked by regression tests against about 10 committed recordings (ADR-013).

## How it's built

- Every change goes through a feature branch and a pull request. GitHub Actions runs the app tests (iOS simulator) and the package tests (macOS) on each one, and `main` only accepts pull requests that pass.
- Risky code is tested first: the saved format, failure paths (an unreadable file, a failed save, a file from a newer version) and the rules behind them. ViewModel tests use fakes such as `FakeRepCounter`, `FailingWorkoutStorage` and `TestClock` instead of real storage, sensors or time; storage tests use real temporary files. `AppWiringTests` checks that one unreadable file doesn't affect the others, for example `unreadableExercisesFileDoesNotAffectWorkouts`.
- Logic with no UI lives in a separate package (`WorkoutCore`), so most tests run on the Mac without a simulator.
- Releases are semantic-version tags on `main` (`v0.1.0` to `v0.1.3`), each shipped as a TestFlight build.
- Hard-to-reverse decisions are recorded as ADRs before or while they are built: 22 so far, 6 of them still proposed.

## Architecture

```
Views  →  ViewModels  →  Services / Persistence  →  Models
```

- MVVM, with dependencies pointing one way only. ViewModels never import SwiftUI.
- Real implementations are created in one place, the composition root in `EpochLiftsApp.swift`, so a new rep source or storage backend needs no changes to views or ViewModels. Tests and previews pass fakes instead.
- `WorkoutCore`, a local Swift package, holds the models, persistence, rep counting and input parsing, so the iOS and watchOS apps share them. The rep detector will live there too. Its tests run on the Mac with `swift test`.
- Planned for V0.2: after each set, rep detection runs on the Watch over the whole recording and sends a small count message to the phone. The raw ~100 Hz motion recording transfers separately.

```
Watch                                            iPhone
CoreMotion ~100 Hz
  → rep detection after the set (WorkoutCore)
  → RepEvents ────── tiny message at Finish ────▶ WatchRepCounter → ViewModel → UI
  → raw recording ── file transfer after set ───▶ saved for replay tests + ML
```

## Tech stack

Built:
- Swift 6 with strict concurrency (data races are compile errors), SwiftUI, `async`/`await`, `AsyncStream`
- Swift Testing unit tests; GitHub Actions CI on pull requests and pushes to main
- Persistence: versioned JSON files with atomic writes, behind a storage interface (repository pattern)
- watchOS app: CoreMotion for motion data, HealthKit (`HKWorkoutSession`) to keep recording with the wrist down
- Python and NumPy for the rep-counting prototype, Matplotlib for its charts

Planned:
- WatchConnectivity (V0.2)
- Core ML, Create ML and scikit-learn for rep-quality models (V0.3)

## Getting started

Requirements:
- Xcode 27.2 or later (the project uses Xcode's JSON `.xcproj` project format)
- iOS device or simulator, minimum iOS version 17.0
- Apple Watch: required for motion features once V0.2 lands; the simulators don't provide real motion data

Run:
```bash
git clone https://github.com/Evan-King-dev/epoch-lifts.git
cd epoch-lifts
open EpochLifts.xcodeproj
```
Then build and run with ⌘R, and run the app tests with ⌘U. The `WorkoutCore` package tests run separately on the Mac:
```bash
cd WorkoutCore && swift test
```

## Project structure

```
EpochLifts/            iOS app: views and ViewModels
EpochLiftsWatch/       watchOS companion app: records and labels each set's motion
EpochLiftsTests/       App tests: ViewModel, wiring and formatting (run in the iOS simulator)
WorkoutCore/           Shared Swift package: models, persistence, rep counting, input parsing; rep detection (planned)
prototype/             Python: recording reader, rep-counting prototype and its evaluation
docs/                  Design notes and decision records
```

## License

© 2026 Evan King. All rights reserved. Code shared for portfolio viewing.
