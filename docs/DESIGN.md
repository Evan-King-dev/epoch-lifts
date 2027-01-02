# Epoch Lifts: Design and Decisions

How Epoch Lifts is built and why. Each decision is recorded as an Architecture Decision Record (ADR) with its context, decision, alternatives and consequences. An ADR's status is Proposed, Accepted (not built yet), Partly built or Implemented, with the version it belongs to until it is fully built. Numbers are permanent; the next free one is ADR-023. Versions and planned features are in [ROADMAP.md](ROADMAP.md).

**Start here:** [ADR-008](#adr-008-workout-storage-protocol-with-a-json-file) (a bad file can't wipe saved history), [ADR-009](#adr-009-one-protocol-for-all-rep-sources) (one interface for every source of reps) and [ADR-012](#adr-012-rep-detection-on-the-watch-after-the-set) (count after the set, not during it).

| ADR | Decision | Status |
|---|---|---|
| [001](#adr-001-apple-watch-as-the-motion-sensor) | The Apple Watch is the motion sensor | Partly built (V0.2) |
| [002](#adr-002-mvvm) | MVVM where a screen has state and logic | Implemented |
| [003](#adr-003-observable-swift-6-and-asyncstream) | `@Observable`, Swift 6 strict concurrency and `AsyncStream` from the start | Implemented |
| [004](#adr-004-iphone-only-ios-17-minimum) | iPhone only, iOS 17 minimum | Implemented |
| [005](#adr-005-shared-swift-package-workoutcore) | Code shared with the Watch lives in the local package `WorkoutCore` | Implemented |
| [006](#adr-006-stable-exercise-ids-and-units) | Fixed string IDs for built-in exercises; weights stored in pounds as entered | Implemented |
| [007](#adr-007-workout-data-model) | Codable structs; each logged exercise keeps a copy of its exercise | Implemented |
| [008](#adr-008-workout-storage-protocol-with-a-json-file) | Versioned JSON files behind a storage protocol; a bad file is never overwritten | Implemented |
| [009](#adr-009-one-protocol-for-all-rep-sources) | Every rep source implements `RepCountingService` | Implemented |
| [010](#adr-010-rep-events-carry-metrics) | Rep events carry optional per-rep metrics | Implemented |
| [011](#adr-011-workout-viewmodel-and-set-input) | Set flow in `WorkoutViewModel`; parsing and history rules in `WorkoutCore` | Implemented |
| [012](#adr-012-rep-detection-on-the-watch-after-the-set) | Rep detection runs once on the Watch, after the set, over the whole recording | Accepted (not built yet, V0.2) |
| [013](#adr-013-fixture-tests-python-prototype-and-replay-counter) | The detector is prototyped in Python and checked in Swift against recorded fixtures | Partly built (V0.2) |
| [014](#adr-014-signal-processing-for-counting-ml-for-quality) | Signal processing counts reps; small personal ML models judge rep quality | Proposed (V0.3) |
| [015](#adr-015-the-phone-owns-workout-history) | The phone owns workout history; the Watch keeps only undelivered sets | Proposed (V0.2) |
| [016](#adr-016-rep-counter-chosen-per-set) | The composition root picks the rep counter for each set | Proposed (V0.2) |
| [017](#adr-017-binary-recording-files-with-a-json-header) | Recordings are binary Float32 files with a JSON header | Implemented |
| [018](#adr-018-rest-timer-and-rest-alerts) | The rest timer is a value type; alerts go through a protocol | Implemented |
| [019](#adr-019-custom-exercises) | Custom exercises get permanent `custom-` IDs and their own file | Implemented |
| [020](#adr-020-workout-templates) | Templates get their own file and never share IDs with workouts | Implemented |
| [021](#adr-021-exercise-stats-are-derived-never-stored) | Exercise stats are derived from saved sets, never stored | Implemented |
| [022](#adr-022-recording-transfer-and-storage) | The Watch keeps each recording until the phone confirms it is saved | Partly built (V0.2) |

## 1. Goals and constraints

### Goals

1. A usable manual workout log from the first release.
2. Automatic rep counting and rep-quality feedback from motion data, added without reworking the app.
3. A codebase that is easy to test and read.

### Constraints

- One developer, about 8–10 hours a week.
- Hardware is limited to an iPhone and an Apple Watch.
- The iOS and watchOS simulators provide no real motion data, so sensor code must be testable without a device.

### Core requirement

Rep data can come from manual input, the Watch or a recording without changes to the UI. Most of the decisions below follow from this.

## 2. Architecture

```
Views → ViewModels → Services / Persistence → Models
```

| Layer | Responsibility |
|---|---|
| Models | `Codable` data, the built-in exercise catalogue (`ExerciseType.defaults`) and the pure rules on them: workout history (`WorkoutHistory`, ADR-011), rest countdown (`RestTimer`, ADR-018), custom exercises (`ExerciseCatalogue`, ADR-019), templates (`TemplateList`, `TemplateDraft`, ADR-020), exercise stats (`ExerciseHistory`, ADR-021) |
| Services | Rep counting, rest alerts |
| Persistence | Saving and loading workouts, custom exercises and templates behind protocols |
| ViewModels | Screen state, input validation, service calls; input parsing and checking are in `SetInput` and `SetDraft`, history rules in `WorkoutHistory` (ADR-011) |
| Views | Layout and display; forward user actions to the ViewModel |

Dependencies point one way. Models do not know about services, services do not know about views, and ViewModels do not import SwiftUI.

Dependencies are passed in through `init`. Real implementations are created in one place per app, the composition root: `EpochLiftsApp.swift` on the phone and `EpochLiftsWatchApp.swift` on the Watch. Tests and previews pass fakes instead. There are no singletons and no dependency injection framework, so every dependency is visible in a type's initializer.

## 3. Decision records

#### ADR-001: Apple Watch as the motion sensor

**Status:** Partly built (V0.2)

**Context:** Options for the motion source:

| | Bluetooth bar sensor | iPhone mounted on body | Apple Watch |
|---|---|---|---|
| Cost | ~$50–200+ | None | None (already owned) |
| Measures | The bar | Mount location | The wrist |
| Attachment | Included | Needs a mount; risk to phone | Already worn |
| Raw data access | Depends on vendor | Full | Full |
| Phone free during a set | Yes | No | Yes |

**Decision:** Apple Watch. The Watch app and its motion recording are built; WatchConnectivity is not.

**Consequences:**
- Requires a watchOS target, `HKWorkoutSession` (keeps sensors running when the wrist is lowered) and WatchConnectivity.
- Measures the wrist, not the bar. Works for lifts held in the hands, less well for leg machines. Velocity is less precise than with a bar sensor.
- Existing apps already count reps from Watch motion, so the approach is known to work.
- The Watch app is a companion app, embedded in and shipped with the iOS app, with watchOS 10 as its minimum to match WorkoutCore (ADR-004).

#### ADR-002: MVVM

**Status:** Implemented

**Context:** SwiftUI needs a place for state and logic that survives view updates and can be unit tested. Swappable rep sources also need a layer between views and services.

**Decision:** MVVM where it is useful. Screens with state and logic get a ViewModel; simple display views (such as a history row) take a model directly.

**Alternatives:**
- MV (no ViewModels): simpler for CRUD apps, but swappable rep sources push logic back into a middle layer.
- The Composable Architecture: highly testable, but a large third-party dependency with a steep learning curve.
- VIPER or full Clean Architecture: too much structure for one developer.

**Consequences:** ViewModels are plain classes and straightforward to test. `WorkoutViewModel` may grow too large; it will be split when sensor state is added.

#### ADR-003: `@Observable`, Swift 6 and `AsyncStream`

**Status:** Implemented

**Decision:**
- `@Observable` instead of `ObservableObject`. Views update only when the properties they read change, which matters when sensor data arrives several times a second. Nested observable objects also work correctly.
- Swift 6 language mode with strict concurrency from the start. Sensor callbacks, Watch messages and UI updates run on different threads, and the compiler catches data races. Enabling it later in a larger codebase is costly.
- `AsyncStream` for rep events instead of Combine. It fits Swift concurrency and wraps callback-based APIs easily.
- The app target keeps Xcode's default `MainActor` isolation: almost all app code is UI-bound, so it needs no annotations. `WorkoutCore` and the test target keep `nonisolated` as the default and mark main-actor code explicitly (`@MainActor` on `RepCountingService` and the ViewModel tests), because the package is shared with the Watch and its logic shouldn't be tied to the main actor.

#### ADR-004: iPhone only, iOS 17 minimum

**Status:** Implemented

**Context:** The Xcode template targets iPhone, iPad, Mac and Vision Pro. Each extra platform adds layouts to test and APIs to check, and the motion features depend on an iPhone paired with an Apple Watch.

**Decision:**
- The app runs on iPhone only.
- Minimum iOS 17.0, the earliest version that supports `@Observable` (ADR-003).
- `WorkoutCore` supports iOS 17 and watchOS 10 (the matching Watch release). It also lists macOS 14 so its tests can run on a Mac without a simulator.

**Alternatives:**
- iPhone and iPad: little extra work for manual logging, but every screen needs a second layout. Can be added later.
- iOS 18 or later: newer APIs without availability checks, but it excludes devices still on iOS 17.

**Consequences:** APIs newer than iOS 17 need `if #available` checks. Adding iPad later means changing the target's device family and testing layouts; no architecture changes.

#### ADR-005: Shared Swift package `WorkoutCore`

**Status:** Implemented

**Context:** The iOS and watchOS apps both need the models, `RepEvent` and the detection code.

**Decision:** A local Swift package, created during project setup.

**Consequences:** Detection is implemented and tested once. Creating the package now is cheap; moving code into one later is not.

#### ADR-006: Stable exercise IDs and units

**Status:** Implemented

**Decision:**
- Built-in exercises are defined in `ExerciseType.defaults` with fixed string IDs such as `"bench-press"`. IDs generated at launch would break history grouping and per-exercise ML templates.
- From the first device install, built-in exercise IDs are add-only: never removed or renamed. Saved sets reference these IDs, and a renamed ID splits that exercise's history in two.
- Weights are stored in pounds, exactly as entered (`weightLb`). Local gyms use pound plates, and storing kilograms would turn entered values like 225 lb into 102.058… kg, with rounding errors when converted back for display.
- Physics and ML code that needs kilograms converts with a single `weightKg` property (`weightLb × 0.45359237`), added when first needed in V0.3. Rep detection does not use weight.
- Time and sensor data use SI units (seconds, m/s²).

**Alternatives:** Store kilograms and convert to pounds for input and display (the original version of this decision). Rejected because every input and display would need conversion and rounding.

#### ADR-007: Workout data model

**Status:** Implemented

**Context:** The first models define the saved JSON format, which every later version must still decode (ADR-008). They live in `WorkoutCore` so the Watch app can use them.

**Decision:**

```
Workout          id, startedAt, endedAt?, exercises: [LoggedExercise]
LoggedExercise   id, exercise: ExerciseType, sets: [LoggedSet], restDuration?
LoggedSet        id, reps, weightLb, completedAt, repSource: RepCountSource
ExerciseType     id (stable string), name
RepCountSource   manual | watch | replay
```

How they nest:

```
Workout                              one gym visit
└─ exercises: [LoggedExercise]       each exercise you did in it
   ├─ exercise: ExerciseType         which exercise (copied from the catalogue)
   └─ sets: [LoggedSet]              the sets you did
      └─ repSource: RepCountSource   manual, watch or replay
```

- "Logged…" types are what you actually did; `ExerciseType` is the catalogue entry. `RepCountSource` says where a set's rep count came from. Per-rep data (`RepMetrics`, ADR-010) is a separate, later field on `LoggedSet`, not a replacement for it.
- Models are structs (or enums for fixed value sets), so copies never share state.
- A `LoggedExercise` stores a copy of its `ExerciseType`, so history keeps the name even if the catalogue changes, and views need no lookup.
- `LoggedExercise.restDuration` is the planned rest in seconds, not the rest taken. It is copied unchanged from the template entry when a workout starts (ADR-020), and clamped when used, never when stored. Nil means the global duration (ADR-018): exercises added by hand, template entries with no rest of their own, and workouts saved before the field existed.
- `weightLb` of 0 means bodyweight.
- `Workout.endedAt` is nil while the workout is in progress. `isActive` and `totalSets` are computed. `duration(now:)` takes the current time as a parameter so it can be tested.
- Workouts, logged exercises and sets use UUIDs generated once at creation. Only catalogue exercises need stable IDs (ADR-006).
- Not included yet: recording IDs, rep metrics. Each will be added as an optional field or a separate feature when needed.

**Alternatives:**
- Store only `exerciseID` in a `LoggedExercise`: smaller, but every view would need the catalogue to show a name.
- Optional weight with nil for bodyweight: more precise, but adds nil handling everywhere for little benefit.
- Rest looked up through a template ID: editing or deleting the template would change a running workout. Rest in `UserDefaults` by exercise ID: two stores that must agree. Rest in memory only: lost on relaunch.

**Consequences:** The saved format follows these types directly. `formatVersion` belongs to the file wrapper added with persistence (step 2), not to the models.

#### ADR-008: Workout storage protocol with a JSON file

**Status:** Implemented

**Context:** The first version stored workouts as JSON in `UserDefaults`, which is intended for small settings. Workout history grows without limit.

**Decision:** A `WorkoutStorage` protocol with two implementations: `FileWorkoutStorage`, a JSON file in the app's Application Support folder, and `InMemoryWorkoutStorage` for tests and previews. Application Support rather than Documents: once file sharing is turned on, Documents becomes visible and deletable in the Files app. Both folders are backed up.

**Rules:**
- The saved file includes a `formatVersion` so older formats can be migrated.
- New model fields are optional so older files still decode without migration. Loading never rewrites the file; the next save writes the current version.
- A file's `formatVersion` goes up when what it saves has changed since the last build released to TestFlight (a new field, enum case or meaning), once per release. Reason: an older build reads an unknown field without error, then erases it on its next save; refusing the file keeps the data. Each file has its own version: `workouts.json` is at 2 (`LoggedExercise.restDuration`), `exercises.json` and `templates.json` at 1.
- Decode failures are logged. Saved history is never replaced with an empty list.
- Raw sensor recordings are separate files referenced by ID, not stored in the workout JSON.
- The storage code lives in `WorkoutCore`, so its tests run on the Mac with `swift test` and the Watch can reuse it.
- The API is synchronous (`loadWorkouts() throws`, `saveWorkouts(_:) throws`) and saves the whole history at once. The file is small, so this is fast enough on the main thread. If the history grows large, the protocol becomes `async`.
- A missing file loads as an empty list. A corrupt file, or one with a newer `formatVersion`, throws and is left untouched. For a newer `formatVersion` the app says the data is from a newer version and to update the app; saving stays off either way, for that file only.
- Saves are atomic: the file is written in full to a temporary location, then swapped in.

**Consequences:** An older build can't load a file saved in a newer format, so nothing logged on it is saved; the fix is a new build. A database such as SwiftData would only be worth it if history becomes too large to load and save whole, or needs queries; that would change the protocol, not just add an implementation.

#### ADR-009: One protocol for all rep sources

**Status:** Implemented

**Context:** Reps can come from manual input, the Watch or a recording. The UI should not depend on which.

**Decision:** Every source implements `RepCountingService`:

```swift
@MainActor
protocol RepCountingService: AnyObject {
    var count: Int { get }       // current count, never negative
    var repEvents: AsyncStream<RepEvent> { get }
    var sourceType: RepCountSource { get }
    func startCounting()
    func stopCounting()
    func reset()
    func correctCount(to reps: Int)   // user correction after the set, for any source
}
```

- `correctCount(to:)` is part of the protocol because sensors can miscount. Users can correct any source, and the ViewModel never casts to a concrete counter.
- `completeSet` takes no rep count. It reads the count from the active counter.
- `count` lets `completeSet` read the count directly instead of tracking the last event. `correctCount(to:)` treats negative numbers as 0.
- The protocol is `@MainActor`, like the ViewModel, so counters need no locks. Sources that get data on other threads (the Watch) switch to the main actor before updating.
- Every change to `count` (a rep, a correction, a reset) sends a `RepEvent`.
- Reps are entered or corrected only after the set, in a number box, so the user never touches the phone mid-set. `correctCount(to:)` takes the typed number rather than a +/- difference, so a late sensor event can't shift the saved count away from what the user typed. Corrections are meant for after `stopCounting()`.
- `ManualRepCounter` is the no-sensor source: used without a Watch, for exercises the wrist can't count, or when the Watch disconnects.

**Consequences:** Adding a source means writing one class and adding it to the counter choice in the composition root (ADR-016, proposed).

#### ADR-010: Rep events carry metrics

**Status:** Implemented

**Context:** A plain count is enough for manual input. Motion sources need to attach per-rep data (duration, range of motion, velocity) for feedback and ML.

**Decision:**

```swift
struct RepEvent: Sendable {
    let count: Int
    let metrics: RepMetrics?   // nil for manual input
}
```

`RepMetrics` is an empty placeholder until motion sources add its fields in V0.2.

**Consequences:** The protocol is the most expensive part of the design to change, since every source and the ViewModel depend on it. Including metrics now avoids a later breaking change.

#### ADR-011: Workout ViewModel and set input

**Status:** Implemented

**Decision:**
- `WorkoutViewModel` lives in the app target: it is iPhone screen state, and the Watch will have its own. Pure logic it uses, `SetInput` (parsing the weight and reps boxes), `SetDraft` (one form's boxes and error message, shared by logging and editing a set) and `WorkoutHistory` (the rules for changing the list of workouts), lives in `WorkoutCore` so it is tested with `swift test`.
- Set flow: `beginSet` → `finishSet` → `completeSet` or `cancelSet`. `completeSet` passes the typed reps to `correctCount(to:)` and saves the counter's `count` (ADR-009), so there is no separate correction step.
- Manual counters skip the lifting phase: there is nothing to count during the set, so `beginSet` goes straight to the weight and reps boxes. The ViewModel decides this from the counter's `sourceType`, never its concrete type.
- Validation: weight is 0 or more; reps are a whole number of 1 or more.
- Pre-fill from the latest set of the same `ExerciseType.id` in this workout, otherwise the latest by `completedAt` in any other workout, however old: weight always, reps only when the counter reads 0, so a sensor count is never replaced. This workout comes first, so a clock set back can't make an older workout's set win. If history can't be read, the boxes start empty.
- Editing a saved set changes its weight and reps directly, without the counter or changing `repSource`; the counter's correction (ADR-009) is only for the set in progress.
- After a failed load, saving is off for the session (ADR-008).
- An ended workout with no sets is deleted, so history never holds an empty entry.
- Forgotten workouts: on load and whenever the app returns to the foreground, an active workout whose last activity (its latest set, or its start if it has no sets) is more than 4 hours old is ended at that time. Four hours is longer than any real rest between sets but short enough to end a forgotten workout before the next day's, and ending at the last activity keeps the duration real.

**Alternatives:** ViewModel in `WorkoutCore` (faster tests, but iPhone state in the shared package and `public` everywhere); no pre-fill (simpler, but most sets repeat the last one); pre-fill from this workout only (the first set of every exercise starts empty); asking on launch whether to end an old workout (an extra prompt for a case with one sensible answer); Start and Finish for every source (one flow, but two extra taps per manual set for nothing).

**Consequences:** ViewModel tests need the simulator; the history rules they rely on are also tested on the Mac. Reading `repEvents` live waits for the Watch counter in V0.2.

#### ADR-012: Rep detection on the Watch, after the set

**Status:** Accepted (not built yet, V0.2)

**Context:** WatchConnectivity is not built for continuous streaming at ~100 Hz: messages can be delayed, batched or dropped, and file transfers are queued. Detecting reps while they happen means deciding before a rep is over, with filters that can only look backwards.

**Decision:**
- Rep detection is a pure function in `WorkoutCore` from a whole recording and a `RepDetectionSettings` value (filter cutoff, minimum rep duration, thresholds, with defaults) to the detected reps. It runs once, after Finish, so it may use zero-phase (forward and backward) filtering.
- It runs on the Watch. The Watch sends the count and its `RepEvent`s as a small message; the recording file follows separately (ADR-022). The phone can run the same function on the file later.
- The Watch's count fills the phone's reps box, which has the final say (ADR-015). If the phone is unreachable, the Watch keeps the set and syncs later.
- The exercise's movement path picks the signal: forearm acceleration for presses, forearm angle for elbow bends and arm raises. No signal has been picked for the other paths yet.
- Thresholds scale to each set. For presses, the minimum spacing between peaks comes from the set's own rep length.
- A live count during the set may come later as a separate, display-only estimate. It never decides the saved count.

**Alternatives:**
- Live detection on the Watch, sending `RepEvent`s during the set (the earlier version of this decision): a count while lifting, but backward-looking filters only, harder to tune and test, and two code paths for the final count.
- One general detector for every exercise (the earlier version of this decision): less code, but a press keeps the forearm at nearly the same angle, while a curl or raise shows up most clearly in that angle, so no single signal suits both.
- Fixed thresholds and spacing: simpler, but they fail when a set is lighter, heavier, faster or slower than the ones used for tuning.
- Detection on the phone from the transferred file: one place to run and update it, but the count waits for the file transfer, and offline sets arrive with no count.

**Consequences:**
- The count reaches the phone about a second after Finish without waiting for the file, and offline Watch sets have a count.
- All of a set's `RepEvent`s arrive at Finish (ADR-010).
- Per-rep metrics can be derived from a recording whenever they are needed, so the direction is that metrics are never stored in `workouts.json`. Deleting a recording then loses its metrics, so the deletion policy for recordings of logged sets is decided together with this in stage 2.
- Detection code runs on both platforms (ADR-005).
- Detection needs to know the exercise, and each new movement path needs its own signal and labelled recordings.

#### ADR-013: Fixture tests, Python prototype and replay counter

**Status:** Partly built (V0.2)

**Context:** The simulators provide no motion data, and testing at the gym is slow. The detector is easiest to explore with plots in Python, but ships in Swift.

**Decision:**
- Regression tests call the detection function directly on recorded samples and check the result, with no counter or app involved.
- About 10 short labelled recordings, at most 2 MB in total, are committed as fixtures under `WorkoutCore/Tests/WorkoutCoreTests/Fixtures/`. The full dataset stays outside the repository.
- The detector is prototyped in Python first, in `prototype/` (data paths ignored by git). The prototype is built; the Swift detector, its fixtures and `ReplayRepCounter` are not.
- The prototype uses only steps that are short to write in Swift: Butterworth biquads run forwards and backwards, simple edge padding, autocorrelation to find a press set's rep length, peak spacing based on that length, and thresholds scaled to the set (ADR-012). No library shortcuts with hidden behaviour.
- Python writes each fixture's expected count and rep times. Swift tests check the count exactly and rep times within a tolerance, not the filtered signal sample by sample.
- `ReplayRepCounter` is a thin wrapper that plays a recording through the same detection function and `RepCountingService`, for demos and work in the simulator.

**Alternatives:**
- Swift only: one implementation, but slow to explore and plot.
- Comparing filtered signals sample by sample: catches small drift, but differences in edge padding fail tests without changing any count.
- Git LFS for a larger fixture set: more coverage, but extra tooling for CI and every clone.

**Consequences:**
- Detection changes that break counting fail a test that runs with `swift test`, without a simulator.
- Python and Swift drifting apart shows up as a wrong count or rep time on a fixture.
- Sensor and UI work can be done in the simulator, and the app can be demonstrated without a Watch.

#### ADR-014: Signal processing for counting, ML for quality

**Status:** Proposed (V0.3)

**Context:** Collecting labelled motion data is the most expensive part of the ML work here.

**Decision:**
- Rep counting uses signal processing: smoothing, peak and valley detection, and a minimum rep duration.
- ML is used for rep quality. Each detected rep is one training sample with about 10–20 engineered features (range of motion, concentric and eccentric timing, velocity, smoothness), classified with small classical models.
- Models are personal: trained on one lifter's own recordings (the developer's), so they learn what that lifter's good and faulty reps look like. Training on several lifters may come later.
- Faults (half reps, fast lowering, bouncing) are recorded on purpose and labelled one set at a time.
- Dynamic time warping against a lifter's own good reps gives feedback without any training.

**Risks:**

| Risk | Mitigation |
|---|---|
| Model only fits one lifter | Accepted while models are personal; revisit if other lifters are added |
| Model memorizes one session instead of learning the lifter | Test on sessions from days not in the training set |
| Python and Swift feature code diverge | Run the same recording through both and compare outputs |
| Velocity drift from integrating acceleration | Reset velocity to zero at the top and bottom of each rep |
| Sensor placement varies | Prefer features that do not depend on orientation |

**Limitations:** A single wrist sensor cannot assess full-body form, such as knee position.

#### ADR-015: The phone owns workout history

**Status:** Proposed (V0.2)

**Context:** The Watch counts reps (ADR-012), but the phone keeps the history and runs the set flow (ADR-011). Without rules for who stores and drives what, a set could be lost, saved twice, edited on both devices, or skip the normal set flow.

**Decision:**

Ownership and online sets:

- The phone owns the workout history. The Watch stores only sets it hasn't delivered yet.
- When the phone is reachable, every set runs through the phone's ViewModel, Watch sets included. The phone tells the Watch which exercise is current; Start and Finish pressed on the Watch are forwarded to `beginSet` and `finishSet`. The count is checked in the phone's reps box and saved by `completeSet`, like any other set.
- Only one device drives a given set.

Offline sets:

- When the phone is unreachable, the Watch runs the set itself and keeps the finished set, with its UUID, until the phone confirms it. The phone confirms a set only after it has been saved successfully: never while saving is off after a failed load, and not after a failed save. Unconfirmed sets stay on the Watch and are sent again. Offline sets are added to history as they arrive, without the correction step, and can be deleted afterwards like any set. They are added through a separate path that never changes the phone's set in progress (`setPhase`, `setDraft`).
- An offline set carries its UUID, the workout ID, the `LoggedExercise` ID, reps and `completedAt`. If the exercise was added on the Watch, the Watch creates the `LoggedExercise` ID when the exercise is added and also sends its `ExerciseType`; the phone adds that exercise to the workout only if its ID isn't there yet. The phone fills in the weight with ADR-011's pre-fill rule, where "this workout" is the set's own workout, not the active one; otherwise 0. Sets that arrive together are added in `completedAt` order, so each one sees the sets before it.
- Offline sets pass the same validation as `completeSet`: reps 1 or more, weight 0 or more.
- If the Watch disconnects mid-set: `beginSet` creates the set's UUID and sends it to the Watch. If the Watch finishes that set offline, it keeps that UUID. When the phone receives a set whose UUID matches its own set in progress, it cancels its copy and adds the Watch's. This means `LoggedSet` IDs are created in `beginSet`, not `completeSet`.

Dropped and duplicate sets:

- An offline set that fails validation, or whose workout no longer exists on the phone, is dropped and logged, and its ID is still recorded so resends are ignored. The Watch can't start a workout while the phone is unreachable. A missing workout means it was deleted on the phone, by the user or by the forgotten-workout rule.
- The phone keeps the IDs of every offline set it has received, and ignores any incoming set whose UUID is already in history or in that list. Resending is always safe and a deleted set never comes back.
- A set that is ignored as a duplicate or dropped is still confirmed, once the history and received IDs are saved, so the Watch stops resending it.

Exercise catalogue:

- The phone owns the exercise catalogue, custom exercises included. The Watch gets a read-only list and can't create, rename or archive exercises.
- While the saved custom exercises can't be read, the phone sends no catalogue update and the Watch keeps its last list.
- The phone doesn't check an offline set's exercise against the catalogue: archived, renamed or unknown, it is added to the workout as sent.
- A received set never changes the catalogue.

**Alternatives:**
- The Watch always delivers finished sets: one save path, but correcting a count means editing a set that is already saved, and Watch sets skip the `RepCountingService` correction flow.
- The phone drives every set from its own buttons and the Watch only counts: simplest, but the phone must be in hand for each set, which undercuts ADR-001.
- Both devices keep full copies and merge: most flexible offline, but needs conflict rules, which is a sync engine.

**Consequences:** Watch sets made with the phone reachable use the same path as manual sets, so the core requirement holds for the main source. Offline sets are the one path that skips `completeSet`. `WorkoutStorage` changes: load and save carry the workouts and the received offline set IDs as one value, saved atomically together in the workouts file (ADR-008), so the two can never disagree. The Watch app can't show history beyond the current workout.

**Open:** the forgotten-workout rule must not delete a workout that may still receive offline Watch sets; late sets for an ended workout are added to it.

#### ADR-016: Rep counter chosen per set

**Status:** Proposed (V0.2)

**Context:** The ViewModel takes one counter at launch, but a set may need the Watch or manual counting depending on the exercise and whether the Watch is reachable (ADR-009).

**Decision:** The ViewModel is given a function that returns the counter for a set, called in `beginSet` with the exercise. The composition root supplies the function: the Watch counter when it is reachable and the exercise can be counted from the wrist, otherwise `ManualRepCounter`. The ViewModel still sees only `RepCountingService`. This covers every set run on the phone, including Watch sets started from the Watch (ADR-015); offline Watch sets don't go through `beginSet`.

**Alternatives:**
- The ViewModel holds a Watch and a manual counter and picks: simple, but the ViewModel learns about concrete sources.
- A per-exercise "Count with Watch" setting: clear to the user, but no automatic fallback when the Watch disconnects. Can be added on top later.

**Consequences:** Fallback rules live in one place and can be tested without a Watch. A set keeps the counter it started with until it is completed or cancelled.

#### ADR-017: Binary recording files with a JSON header

**Status:** Implemented

**Context:** Raw recordings become test fixtures and ML data, so changing their format later means converting all of them. The Watch writes about 100 samples a second and transfers each file after the set.

**Decision:**
- One file per recording, one recording per set, written once and never edited. The file starts with the header's length as an unsigned 32-bit little-endian integer, then the UTF-8 JSON header, then the samples. There is no sample count; it follows from the file length. Labels are kept separately (ADR-022).
- The header holds facts known when recording: the format version, the recording ID, the optional ID of the set it belongs to (none in recording mode), the exercise ID, the start date as an ISO 8601 UTC string, the nominal sample rate (100 Hz), the axis names and units, the wrist (`left` or `right`) and crown side (`left` or `right`), the Watch model identifier from `hw.machine`, and the app version and build.
- Header keys: `formatVersion` (starts at 1), `recordingID`, `setID`, `exerciseID`, `startDate`, `sampleRateHz`, `axes`, `wrist`, `crownSide`, `watchModel`, `appVersion`, `appBuild`. `axes` is a list of `{name, unit}` objects, `userAccelerationX` to `rotationRateZ`, with ASCII units `m/s^2` and `rad/s`. IDs are uppercase UUID strings, like `workouts.json`. `setID` and `exerciseID` are left out when there is none; `exerciseID` is always set in stage 1 but optional for later recordings with no exercise picked. The start date has exactly three decimal places (`2026-12-04T15:30:00.123Z`). The JSON is compact with sorted keys and unescaped slashes. `crownSide` is the side of the Watch the crown is on, as the wearer looks at the screen, as watchOS reports it.
- The header's `recordingID` is the recording's identity. Only the phone and Watch rely on the `<ID>.bin` file name; other readers never parse it, since copying can rename a file to `<ID> 2.bin`.
- Labels have their own format version, starting at 1, and the same JSON settings. Keys: `formatVersion`, `recordingID`, `trueReps` (left out after Skip) and `isMessy`.
- Each sample is a row of little-endian Float32 values: the timestamp in seconds since the recording started, always first and not listed in the header's axes, then 9 axes in header order: user acceleration x, y, z and gravity x, y, z in m/s², and rotation rate x, y, z in rad/s. CoreMotion samples are slightly irregular and sometimes dropped, so real timing is kept per sample rather than derived from the sample rate. Float32 timestamps stay precise to under a millisecond for recordings up to an hour.
- The recorder converts values to SI units (ADR-006): CoreMotion's user acceleration and gravity, both in g, are multiplied by 9.80665 to give m/s²; rotation rates are already in rad/s. The format code stores the floats it is given, with no conversion or checks.
- The Watch keeps a set's samples in memory and writes the file once at Finish, under 2.4 MB at the 10-minute cap. Writing never replaces an existing file.
- Readers never change a file. They check only `formatVersion` first and reject one below 1 or newer than they know. They also reject a header length of zero, over 64 KiB or past the end of the file; axes that differ from the version's list; and samples that don't divide into whole rows. Zero samples is valid.
- `recording-v1.bin`, a golden file with known values, is committed with the tests and never regenerated. Swift and Python both check it.
- Gravity is recorded because vertical acceleration and wrist orientation need it, and it can't be rebuilt from the other axes. Wrist and crown side flip the axes' signs, and can't be recovered later either.
- The start date is a string because Swift's default date encoding, seconds since 2001, would be misread by other tools.
- No CSV export: a Python reader in `prototype/` reads the binary files directly.

**Alternatives:**
- CSV everywhere: readable and easy in Python, but about 3–4× larger and slower to write on the Watch.
- Header in a separate file: easier to read by eye, but two files per set to transfer and keep together.
- Sample rate only, no timestamps: smaller, but loses real timing that can't be recovered later.
- 6 axes without gravity: a third smaller, but loses orientation for good.
- Attitude quaternion as well: more orientation detail, but gravity already gives the tilt and the quaternion's heading drifts.
- Int16 samples: half the size, but each axis needs a scale factor and loses precision. Can be added later as a new format version if size becomes a problem.
- Streaming samples to the file during the set: survives an app crash mid-set, but the Watch then needs partial-file recovery. With no sample count in the header, it can be added later without a format change.
- Dropping a partial last row: reads more files, but hides damage. A reader can be relaxed later; data it wrongly accepted can't be taken back.

**Consequences:** About 4 KB a second, so a 40-second set is about 160 KB. Readers check the format version, like the workouts file (ADR-008). Reading and writing recordings is pure code in `WorkoutCore`, tested with `swift test`, and the Python reader checks the format independently.

#### ADR-018: Rest timer and rest alerts

**Status:** Implemented

**Context:** The timer's job is to pull the lifter out of other apps when rest is over, so the alert matters more than the countdown. The Watch (V0.2) will need the same timer.

**Decision:**
- `RestTimer` is a pure value type in `WorkoutCore` that stores when the rest started and ends, never a ticking count. `WorkoutViewModel` owns it.
- The alert goes through a `RestAlert` protocol in `WorkoutCore`. `NotificationRestAlert` (a local notification with sound, also shown while the app is open) is wired in the composition root; tests use a recording fake. The Watch adds its own implementation.
- Notification permission is asked the first time a rest is scheduled. If it is denied, the countdown is shown in the app only.
- A rest lasts as long as the exercise's own `restDuration` (ADR-007), clamped to the allowed range, otherwise the global duration, which is kept in `UserDefaults`, not in the workouts file. Both are read when the set is saved. One function on `LoggedExercise` in `WorkoutCore` decides, for the timer and the workout screen alike.
- An exercise's rest is set in a template (ADR-020), never mid-workout. Adjusting a running rest changes neither the exercise's value nor the global one.
- Rest state is never saved: if the app is closed mid-rest, the scheduled notification still fires.

**Alternatives:** timer logic in the ViewModel only (simpler today, but the Watch would rewrite and retest it); the view scheduling notifications itself (no protocol, but untested logic in a view); a duration on `ExerciseType` (a model change for a choice that belongs to a workout plan).

**Consequences:** The ViewModel takes one more dependency. While the phone is locked, iOS mirrors the notification to a paired Watch with no Watch code.

#### ADR-019: Custom exercises

**Status:** Implemented

**Context:** Saved sets refer to an exercise by ID (ADR-006) and keep a copy of it (ADR-007), so a custom exercise's ID and saved format can't change once released.

**Decision:**
- IDs are `"custom-"` plus a lowercased UUID, created once when the user saves the exercise and never changed. The prefix is only a label and code never parses it: an exercise is custom if it is in the custom list. Built-in IDs never start with `custom-`.
- `CustomExercise` holds an `ExerciseType` and `isArchived`; `ExerciseType` is unchanged. Archiving only hides an exercise from the picker, and restoring keeps its ID. There is no hard delete, and built-ins can't be renamed or archived.
- Storage is `ExerciseStorage`, with `FileExerciseStorage` (`exercises.json` in Application Support) and `InMemoryExerciseStorage`, under the ADR-008 rules. The file holds `formatVersion` (1) and `customExercises`, in creation order; built-ins are never written. `workouts.json` is unchanged.
- The two files fail independently, each with its own saving-off state and error. If the custom exercises can't be read, history and built-ins still work.
- A new exercise is saved before it can be added to a workout. A failed save is undone in memory and shown as an error.
- `ExerciseCatalogue`, a pure value type in `WorkoutCore`, holds the rules. Names are trimmed, each run of whitespace becomes one space, and an empty name is rejected; capitals are kept as typed. Duplicates are compared with `lowercased()`, which ignores the device language, against built-in, active and archived exercises, skipping the one being renamed. Accents count as different.
- Names are checked on create and rename only, never on load or restore, so a new built-in can't make saved data invalid. A name used only by an archived exercise is a separate error, so the UI can offer to restore it.
- A rename changes the catalogue only. Copies in workouts and templates keep the old name, the workout in progress included.
- Per-exercise settings and models are found by `ExerciseType.id`, never by name, and every lookup handles an ID with none.

**Alternatives:** IDs made from names (can clash with later built-ins and stop matching after a rename); a field in `workouts.json` (an older build would erase it on its next save); `isArchived` on `ExerciseType` (copied into history, where it goes out of date).

**Consequences:** A freed name can appear in history under two IDs. A rename that changes the movement can't be detected and mixes two movements under one ID.

#### ADR-020: Workout templates

**Status:** Implemented

**Context:** A template is a named list of exercises to start a workout from. Its saved format and IDs can't change once released.

**Decision:**
- Templates are saved in their own file, `templates.json`, behind `TemplateStorage`, under the ADR-008 rules.
- The file fails independently, with its own saving-off state: if templates can't be read, everything else still works, and if the custom exercises can't be read, templates work from their copies. Changes are made on a copy and kept only if the save succeeds.
- IDs are UUIDs created once and never shared between templates and workouts, in either direction: a reused `LoggedExercise` ID would let deleting an exercise remove saved sets from another workout. The models' initializers take no ID, so code outside `WorkoutCore` can't pass one in.
- An entry's optional `restDuration` is in seconds and nil means the global duration (ADR-018). It is clamped when used, never on load. It is in the format from the first version, so per-exercise rest needed no new one. Saving an edit never clamps a stored value that wasn't changed.
- Duplicate exercises are allowed. There are no target sets, reps or weights, and no dates. Templates can be permanently deleted, unlike custom exercises, because saved sets never refer to them.
- `TemplateList`, a pure value type in `WorkoutCore`, holds the rules. Names follow the exercise name rules (ADR-019) but are unique among templates only, and are checked on create and rename only.
- A template needs at least one exercise when created or changed. One loaded with none is kept and can still be started, so loading never rejects or alters saved data.
- The current name of an exercise comes from one `ExerciseCatalogue` lookup, by ID only, archived exercises included. An ID that isn't in the catalogue keeps the copy's name. Renames never update template copies, and archived exercises stay in templates.
- `TemplateListViewModel` gets the lookup as a function from the composition root, so it doesn't depend on `ExerciseCatalogueViewModel`.
- Starting is one `WorkoutHistory` operation and one save. It takes `PlannedExercise` values (an exercise already looked up, and its rest), never `TemplateExercise` values or IDs, so `WorkoutHistory` knows nothing about templates or the catalogue, and it makes every `LoggedExercise` itself. Order, duplicates and rests are kept. It does nothing if a workout is active. If the save fails, the workout carries on in memory with the error shown.
- "Save as template" works on ended workouts only and keeps every exercise in order, including duplicates and those with no sets. Each stored rest is copied back unchanged, nil included.
- `Workout` doesn't record which template it came from. An optional field can be added if a feature needs it.

**Alternatives:** templates in `workouts.json` or `exercises.json` (one unreadable file would take both down, and an older build would erase them on its next save); only `exerciseID` in a `TemplateExercise` (smaller, but a template would lose its names when the custom exercises can't be read); updating template copies on rename (two files that must be saved together).

**Consequences:** A template's copy can hold an older name, so every screen that shows one must use the lookup. A separate file means a newer template format never stops workouts from loading.

#### ADR-021: Exercise stats are derived, never stored

**Status:** Implemented

**Context:** Exercise history shows every session of one exercise, "last time" while logging, and personal records. Saved sets can be edited and deleted at any time (ADR-011), and later the Watch and offline sets (ADR-015) will add sets by other paths.

**Decision:**
- `ExerciseHistory`, a pure value type in `WorkoutCore`, is built from the saved workouts each time it is shown. Nothing it returns is saved.
- Sets are grouped by `ExerciseType.id`, so renamed copies count. A workout with several copies of an exercise gives one session, its sets merged in `completedAt` order.
- The workout in progress counts towards sessions and records, but "last time" is the newest ended session.
- Records are the heaviest set (ties go to more reps; none if every set is bodyweight) and the most reps in one set (ties go to the heavier weight). A full tie goes to the earliest set. No estimated 1RM.

**Alternatives:** caching records in `workouts.json` (faster to show, but every edit, delete and new path for adding sets would have to update the cache, and a missed update would leave a wrong record saved).

**Consequences:** Every edit, delete and future source of sets is reflected without extra code. Each screen rescans all workouts; fine at a lifter's data size, and a cache can be added later without a format change.

#### ADR-022: Recording transfer and storage

**Status:** Partly built (V0.2)

**Context:** Recordings are the test fixtures and the ML dataset, and a lost one can't be recorded again. `transferFile` is queued, the phone app may not be running, and the system deletes a received file as soon as the receive callback returns. In stage 1 the Watch app only records and labels sets; it doesn't log them.

**Decision:** Recording and labelling on the Watch are built; the transfer to the phone is not.

- One `HKWorkoutSession` runs for the whole gym visit, so the app stays in front and motion keeps flowing with the wrist down. Nothing is saved to Health. CoreMotion updates start and stop with each set.
- A visit starts and ends with buttons (Start Visit, End Visit), so the session is running before the first set and the permission prompt never interrupts one. If permission is denied or the session is lost, the visit stays open with a message and sets can still be recorded. A set in progress when the session is lost is saved immediately, since watchOS can then suspend or close the app.
- The exercise is picked from the built-in catalogue before Start. After Finish, the true rep count is entered with the crown, before the detected count is shown so it can't anchor the entry, with an optional "messy set" flag for anything outside a normal set (a bumped machine, a seat adjusted mid-set, Finish pressed late). Skip leaves the count empty.
- A recording stops itself after 10 minutes. Then, or when motion data fails or the workout session is lost, the set is saved at once without waiting for Finish. Its messy flag starts on, since reps done after the recording ended would make the entered count wrong for the data; the lifter can turn it off.
- If saving the recording or its labels fails, the unsaved part stays in memory with Try Again and Discard, and no new set can start until it is saved or discarded. Discard asks first. Discarding a recording that never saved loses the set; discarding only labels keeps the recording, which the next launch marks as skipped. Unsaved data is still lost if the app closes.
- Labels (format version, recording ID, true reps or none, messy) are kept in a local file next to the recording on the Watch and sent in the metadata of the recording's `transferFile`, never as a second transfer. A recording that was never labelled is sent with no true reps. The phone saves them as `<id>.labels.json` next to `<id>.bin`.
- Assembling a recording: time zero is the first sample. Each sample's time is its CoreMotion timestamp minus the first one's, worked out in `Double` and then stored as `Float32`, since the timestamps are too large for `Float32` to keep milliseconds. The start date is when the first sample was delivered, so it is late by the delivery delay, or the Start press if no sample arrives. Samples are stored as given, in arrival order and in the Watch's own axes; readers apply the signs for wrist and crown. The first sample at 600 s or later is rejected and ends the recording (the 10-minute cap). A recording with no samples is still written, labelled and sent. The assembly reads no clock and never the system uptime, a required-reason API the Watch app has no privacy manifest for.
- Device facts: wrist and crown side are read from the Watch's orientation setting at each Start. The model identifier is stored as `hw.machine` returns it, simulator included.
- Watch storage: recordings are named from the header's `recordingID` as `<ID>.bin` and `<ID>.labels.json` in one folder. A `.bin` with no labels file is unlabelled; a `.bin` with labels is unconfirmed. A labels file is written once (temporary file, then move, never overwriting) and only next to an existing `.bin`. A recording is queued for transfer only once its labels file exists, so a recording still being labelled is never sent.
- The phone moves the received file out of the inbox synchronously inside `session(_:didReceive:)`, which runs off the main thread, with no hop to the main actor first. Only the confirmation and UI updates go to the main actor.
- A recording counts as saved when both `<id>.bin` and `<id>.labels.json` exist. An existing `.bin` is never overwritten; a resend writes only a missing labels file.
- Once a recording is saved, the phone confirms with `transferUserInfo`, whose queued delivery survives the Watch being out of reach. If the move or save fails, the error is logged and nothing is confirmed.
- The Watch deletes a recording and its labels file only when the confirmation arrives. On launch it resends every unconfirmed recording that isn't still in `outstandingFileTransfers`.
- On confirm: the Watch deletes the `.bin` first, then the labels file. A confirm for an ID it no longer has is ignored. A failed delete is logged and the recording is resent later.
- On launch: before the UI appears and before WatchConnectivity activates, the Watch deletes leftover temporary files and labels files with no `.bin`, then gives any `.bin` with no labels file a Skip labels file (no true reps, not messy), since nothing can be mid-labelling at launch. This runs only at launch. It never deletes a `.bin`, and it leaves files it doesn't recognise alone. Only recordings with both files are ever sent.
- Both messages carry a `type` (`recording` or `recordingSaved`) and a `version`, separate from the file format versions. An unrecognised message is logged and ignored, and ignored means never confirmed: the phone doesn't confirm an unknown recording message, so the Watch keeps the file and resends it after the phone app updates, and the Watch keeps the file if a `recordingSaved` is unknown.
- Both devices keep recordings in Application Support, never Documents. The phone keeps them until deleted by hand from a plain recordings list (Share, Delete, and Delete All with a warning that deletion is permanent), and includes them in device backups.

**Alternatives:**
- Delete on the Watch when the transfer finishes: simpler, but a file the phone failed to save is lost.
- `sendMessage` for the confirmation: immediate, but both apps must be reachable at that moment.
- Labels as a second transferred file: two files to transfer and keep together, the problem ADR-017 avoids.
- Labels entered on the Mac afterwards: no Watch UI, but counts are remembered hours later instead of seconds.
- Recordings excluded from backup: smaller backups, but a lost phone loses the dataset.
- A workout session per set: simpler state, but a start-up delay before every set and the app leaves the screen between sets.
- A visit that starts with the first set and ends after an idle time: no extra taps and nothing to forget, but a wrist lowered right after the first Start could leave a gap in that recording. A forgotten End Visit only costs battery.

**Consequences:** Recordings use the same confirm-then-delete rule as offline sets (ADR-015), so resending is always safe, and a recording is never sent before it is labelled. The phone's receive code is a synchronous function tested with temporary files. The Watch keeps unconfirmed recordings with no size cap for now. Recordings of logged sets, and when they are deleted, are decided in stage 2.

## 4. Testing

- Tests use Swift Testing (`@Test`, `#expect`) rather than XCTest: less boilerplate, and parameterized tests are built in.
- Layers are built bottom-up. Each step ends with passing tests and a commit.
- ViewModels are tested with a fake rep counter and `InMemoryWorkoutStorage`.
- Persistence is tested by saving and reloading data, including corrupt files, a newer `formatVersion` and failed saves, which must leave the old file untouched.
- From V0.2, rep detection is tested by running the detection function directly on recorded motion files.
- CI (GitHub Actions) runs the package, app and Python prototype tests on pull requests and pushes to main.

## 5. Build order

Steps 0 to 16 are done. Step 18 has started, ahead of step 17.

0. Project setup, repository, documentation
1. Models and exercise catalogue
2. Persistence
3. Rep counting protocol and manual counter
4. ViewModel
5. Composition root
6. Unstyled views
7. CI
8. Edit saved sets
9. Device testing and TestFlight
10. Rest timer (ADR-018)
11. Custom exercises (ADR-019): models, storage and catalogue rules first, then the app
12. Workout templates (ADR-020): models, storage and list rules first, then the app
13. Exercise history (ADR-021): sessions, "last time" and personal records derived from saved sets

V0.2 (Apple Watch), stage 1: get motion data off the Watch, then a simple rep detector. No change to `workouts.json`.

14. Recording format (ADR-017): writer and reader in `WorkoutCore`, tests first, plus a Python reader
15. watchOS target `EpochLiftsWatch` (`com.evanking.EpochLifts.watchkitapp`): companion app only, watchOS 10, skeleton screens
16. Watch recorder: workout session per visit, exercise picker, Start and Finish, labelling with the crown (ADR-022)
17. Transfer to the phone, confirm-then-delete, and a plain recordings list with Share and Delete (ADR-022)
18. Data collection and a Python detector prototype with raw-vs-filtered plots
19. Swift rep detector in `WorkoutCore` with fixture regression tests (ADR-012, ADR-013)
20. In recording mode, the Watch shows the detected count beside the entered one

V0.2, later stages: replay counter, the Watch count in the phone's set flow (ADR-015, ADR-016), range-of-motion validation.

ADRs were renumbered on 2026-11-22 into the order decisions were made; commits before then use the old numbers.
