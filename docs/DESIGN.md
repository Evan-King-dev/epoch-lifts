# Epoch Lifts: Design and Decisions

How Epoch Lifts is built and why. Each decision is recorded as an Architecture Decision Record (ADR) with its context, decision, alternatives and consequences. An ADR's status is Proposed (in [ROADMAP.md](ROADMAP.md)), Accepted (not built yet) or Implemented.

| ADR | Decision | Status |
|---|---|---|
| [001](#adr-001-apple-watch-as-the-motion-sensor) | The Apple Watch is the motion sensor | Accepted (not built yet) |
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
| [018](#adr-018-rest-timer-and-rest-alerts) | The rest timer is a value type; alerts go through a protocol | Implemented |
| [019](#adr-019-custom-exercises) | Custom exercises get permanent `custom-` IDs and their own file | Implemented |
| [020](#adr-020-workout-templates) | Templates get their own file and never share IDs with workouts | Implemented |
| [021](#adr-021-exercise-stats-are-derived-never-stored) | Exercise stats are derived from saved sets, never stored | Implemented |

ADR-012 to 017 and ADR-022 are proposed in [ROADMAP.md](ROADMAP.md).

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

Dependencies are passed in through `init`. Real implementations are created in one place, the composition root in `EpochLiftsApp.swift`; tests and previews pass fakes instead. There are no singletons and no dependency injection framework, so every dependency is visible in a type's initializer.

## 3. Decision records

### Foundations

#### ADR-001: Apple Watch as the motion sensor

**Status:** Accepted (not built yet, V0.2)

**Context:** Options for the motion source:

| | Bluetooth bar sensor | iPhone mounted on body | Apple Watch |
|---|---|---|---|
| Cost | ~$50–200+ | None | None (already owned) |
| Measures | The bar | Mount location | The wrist |
| Attachment | Included | Needs a mount; risk to phone | Already worn |
| Raw data access | Depends on vendor | Full | Full |
| Phone free during a set | Yes | No | Yes |

**Decision:** Apple Watch.

**Consequences:**
- Requires a watchOS target, `HKWorkoutSession` (keeps sensors running when the wrist is lowered) and WatchConnectivity.
- Measures the wrist, not the bar. Works for lifts held in the hands, less well for leg machines. Velocity is less precise than with a bar sensor.
- Existing apps already count reps from Watch motion, so the approach is known to work.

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

### V0.1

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

**Consequences:** Adding a source means writing one class and adding it to the counter choice in the composition root (ADR-016, proposed in [ROADMAP.md](ROADMAP.md)).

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

### After V0.1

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

## 4. Testing

- Tests use Swift Testing (`@Test`, `#expect`) rather than XCTest: less boilerplate, and parameterized tests are built in.
- Layers are built bottom-up. Each step ends with passing tests and a commit.
- ViewModels are tested with a fake rep counter and `InMemoryWorkoutStorage`.
- Persistence is tested by saving and reloading data, including corrupt files, a newer `formatVersion` and failed saves, which must leave the old file untouched.
- From V0.2, rep detection is tested by running the detection function directly on recorded motion files.
- CI (GitHub Actions) runs the package and app tests on pull requests and pushes to main.

## 5. Build order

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
