# Epoch Lifts

[![CI](https://github.com/Evan-King-dev/epoch-lifts/actions/workflows/ci.yml/badge.svg)](https://github.com/Evan-King-dev/epoch-lifts/actions/workflows/ci.yml)

A workout tracker for iPhone, built solo in Swift 6 and SwiftUI. Manual logging is on TestFlight (v0.1.3). Next is Apple Watch rep counting from wrist motion, then per-rep feedback from small on-device ML models.

## Why this project

Typing in every rep gets tedious, and a lot of people stop logging because of it. I want the Watch to count reps and the motion data to say something useful about each one. It's also how I'm learning iOS and watchOS development, motion signal processing and on-device ML alongside my software engineering degree.

## Features

Working now (v0.1.3 on TestFlight):
- Manual workout logging: exercises, sets, reps, weight, history
- Edit a saved set's weight and reps
- Rest timer that starts when a set is saved
- Custom exercises: create, rename, archive and restore
- Workout templates: create one from scratch or from a past workout, start a workout from it, edit or delete it, set rest per exercise
- Exercise history: past sessions, "last time" while logging, heaviest set and most reps

Next, V0.2 (Apple Watch):
- Raw motion recording on the Watch, and replay for testing and ML datasets
- Rep counting from wrist motion (CoreMotion)
- Range-of-motion validation, so partial reps don't count

Later:
- CSV/JSON export (after V0.2)
- Per-rep feedback: tempo, consistency, velocity loss as a fatigue measure (V0.3)
- Personal ML rep-quality models trained on the developer's own motion data (V0.3)

The UI is deliberately unstyled (standard `Form`, `List` and `Button`) until every functional feature planned for v1 is built.

Versions, planned features and proposed design decisions are in [docs/ROADMAP.md](docs/ROADMAP.md).

## Design decisions

The core requirement is that rep data can come from manual input, the Watch or a replayed recording without changing any UI code. Each decision is recorded with its alternatives in [docs/DESIGN.md](docs/DESIGN.md).

- Rep sources sit behind one protocol, `RepCountingService`. Manual input uses it today. The Watch and replay counters will use the same protocol, so they need no UI changes (ADR-009).
- A bad file never wipes saved history. Each file carries a `formatVersion`. A corrupt or newer file throws and is left untouched, and saving turns off for that file only. Saves are atomic (ADR-008).
- Swift 6 strict concurrency from the first commit, because sensor callbacks, Watch messages and UI updates run on different threads (ADR-003).
- Personal records are derived from saved sets each time instead of cached, so an edit or delete can't leave a wrong record (ADR-021).
- Every feature lands as a branch and a pull request. CI runs the tests on each one, and the risky parts (saved format, failure paths) are tested first.

## Architecture

```
Views  →  ViewModels  →  Services / Persistence  →  Models
```

- MVVM, with dependencies pointing one way only. ViewModels never import SwiftUI.
- Real implementations are created in one place, the composition root in `EpochLiftsApp.swift`, so a new rep source or storage backend needs no changes to views or ViewModels. Tests and previews pass fakes instead.
- `WorkoutCore`, a local Swift package, holds the models, persistence, rep counting and input parsing, and later the rep-detection code, for both the iOS and watchOS apps. Its tests run on the Mac with `swift test`.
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
- Swift 6 with strict concurrency, SwiftUI, Swift Concurrency (`async`/`await`, `AsyncStream`)
- Swift Testing unit tests; GitHub Actions CI on pull requests and pushes to main
- Persistence: Codable JSON files behind a storage protocol (repository pattern)

Planned:
- watchOS, CoreMotion, HealthKit (`HKWorkoutSession`), WatchConnectivity (V0.2)
- Python for prototyping the rep detector (V0.2); Core ML, Create ML and scikit-learn for rep-quality models (V0.3)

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
EpochLiftsTests/       App tests: ViewModel, wiring and formatting (run in the iOS simulator)
WorkoutCore/           Shared Swift package: models, persistence, rep counting, input parsing; rep detection (planned)
docs/                  Design notes and decision records
```

## License

© 2026 Evan King. All rights reserved. Code shared for portfolio viewing.
