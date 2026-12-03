# Epoch Lifts: Roadmap

What comes next, and the design decisions proposed for it. Decisions already in effect are in [DESIGN.md](DESIGN.md). A proposed decision moves there once it is accepted, when its version starts.

## Versions

| Version | Scope |
|---|---|
| **V0.1** | Manual tracking: pick exercises, log sets/reps/weight, history. Rebuilt from scratch with tests and clean architecture. |
| **V0.2** | **Apple Watch** motion sensing: auto rep counting, basic range-of-motion (ROM) validation, raw motion recording, replay. |
| V0.2.x | Optional iPhone motion counter (CoreMotion), reusing the Watch detection code. |
| **V0.3** | Per-rep feedback and personal ML rep-quality models trained on my own recorded Watch data. |

## Planned features

### V0.2: Apple Watch

- watchOS app `EpochLiftsWatch`: start and stop sets; the count appears after each set (ADR-012). A live count during the set is a later, display-only option.
- `HKWorkoutSession` keeps the app and sensors running when the wrist is lowered.
- Raw motion recording on the Watch, labelled at the gym and transferred to the phone after each set (ADR-022).
- Rep detection in `WorkoutCore`, with regression tests on recorded and synthetic data.
- `ReplayRepCounter` for simulator work and demos without a Watch.
- Live rep counts on the iPhone and range-of-motion validation.
- Optional: a live raw motion graph.
- The Watch starts with Start/Finish buttons; automatic set start and end is a later option, and button-marked sets become its training data.
- Apple Health export.
- Rest timer on the Watch: avoid a double alert (the mirrored phone notification plus a Watch haptic), and decide whether `beginSet` from the Watch stops the rest, since Watch Start is pressed before lifting.

### After V0.2

- CSV/JSON export via the share sheet.

Later: exercise search and filter, notes, plate calculator, exercise history charts once styling starts.

### V0.3: Feedback and ML

- Per rep: partial reps compared with usual ROM, tempo ("slow the lowering"), bounce and pause detection, consistency score.
- Per set: velocity loss as a fatigue and reps-in-reserve estimate (velocity-based training).
- Over time: trends.
- Optional: automatic exercise detection.
- Not possible with one wrist sensor: full-body form such as knee cave or back rounding.
- An optional reps-in-reserve (RIR) field on `LoggedSet` would collect labels for the velocity-loss model; consider adding it early.

## Proposed decisions

These continue the numbering of ADR-001 to 011 in DESIGN.md; ADR-018 to ADR-021 are recorded there. The next free number is ADR-023.

### ADR-012: Rep detection on the Watch, after the set

**Status:** Proposed (V0.2)

**Context:** WatchConnectivity is not built for continuous streaming at ~100 Hz: messages can be delayed, batched or dropped, and file transfers are queued. Detecting reps while they happen means deciding before a rep is over, with filters that can only look backwards.

**Decision:**
- Rep detection is a pure function in `WorkoutCore` from a whole recording and a `RepDetectionSettings` value (filter cutoff, minimum rep duration, thresholds, with defaults) to the detected reps. It runs once, after Finish, so it may use zero-phase (forward and backward) filtering.
- It runs on the Watch. The Watch sends the count and its `RepEvent`s as a small message; the recording file follows separately (ADR-022). The phone can run the same function on the file later.
- The Watch's count fills the phone's reps box, which has the final say (ADR-015). If the phone is unreachable, the Watch keeps the set and syncs later.
- One general detector. Settings per movement pattern are added only when a fixture fails with the defaults.
- A live count during the set may come later as a separate, display-only estimate. It never decides the saved count.

**Alternatives:**
- Live detection on the Watch, sending `RepEvent`s during the set (the earlier version of this decision): a count while lifting, but backward-looking filters only, harder to tune and test, and two code paths for the final count.
- Detection on the phone from the transferred file: one place to run and update it, but the count waits for the file transfer, and offline sets arrive with no count.

**Consequences:**
- The count reaches the phone about a second after Finish without waiting for the file, and offline Watch sets have a count.
- All of a set's `RepEvent`s arrive at Finish (ADR-010).
- Per-rep metrics can be derived from a recording whenever they are needed, so the direction is that metrics are never stored in `workouts.json`. Deleting a recording then loses its metrics, so the deletion policy for recordings of logged sets is decided together with this in stage 2.
- Detection code runs on both platforms (ADR-005).

### ADR-013: Fixture tests, Python prototype and replay counter

**Status:** Proposed (V0.2)

**Context:** The simulators provide no motion data, and testing at the gym is slow. The detector is easiest to explore with plots in Python, but ships in Swift.

**Decision:**
- Regression tests call the detection function directly on recorded samples and check the result, with no counter or app involved.
- About 10 short labelled recordings, at most 2 MB in total, are committed as fixtures under `WorkoutCore/Tests/WorkoutCoreTests/Fixtures/`. The full dataset stays outside the repository.
- The detector is prototyped in Python first, in `prototype/` (data paths ignored by git). It uses only steps that are short to write in Swift: Butterworth biquads run forwards and backwards, simple edge padding, thresholds and a minimum spacing between peaks. No library shortcuts with hidden behaviour.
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

### ADR-014: Signal processing for counting, ML for quality

**Status:** Proposed (V0.3)

**Context:** Collecting labeled motion data is the most expensive part of any ML work.

**Decision:**
- Rep counting uses signal processing: smoothing, peak and valley detection, and a minimum rep duration.
- ML is used for rep quality. Each detected rep is one training sample with about 10–20 engineered features (range of motion, concentric and eccentric timing, velocity, smoothness), classified with small classical models.
- Models are personal: trained on one lifter's own recordings (the developer's), so they learn what that lifter's good and faulty reps look like. Training on several lifters may come later.
- Faults (half reps, fast lowering, bouncing) are recorded on purpose and labeled one set at a time.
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

### ADR-015: The phone owns workout history

**Status:** Proposed (V0.2)

**Context:** The Watch counts reps (ADR-012), but the phone keeps the history and runs the set flow (ADR-011). Without rules for who stores and drives what, a set could be lost, saved twice, edited on both devices, or skip the normal set flow.

**Decision:**
- The phone owns the workout history. The Watch stores only sets it hasn't delivered yet.
- When the phone is reachable, every set runs through the phone's ViewModel, Watch sets included. The phone tells the Watch which exercise is current; Start and Finish pressed on the Watch are forwarded to `beginSet` and `finishSet`. The count is checked in the phone's reps box and saved by `completeSet`, like any other set.
- When the phone is unreachable, the Watch runs the set itself and keeps the finished set, with its UUID, until the phone confirms it. The phone confirms a set only after it has been saved successfully: never while saving is off after a failed load, and not after a failed save. Unconfirmed sets stay on the Watch and are sent again. Offline sets are added to history as they arrive, without the correction step, and can be deleted afterwards like any set. They are added through a separate path that never changes the phone's set in progress (`setPhase`, `setDraft`).
- An offline set carries its UUID, the workout ID, the `LoggedExercise` ID, reps and `completedAt`. If the exercise was added on the Watch, the Watch creates the `LoggedExercise` ID when the exercise is added and also sends its `ExerciseType`; the phone adds that exercise to the workout only if its ID isn't there yet. The phone fills in the weight with ADR-011's pre-fill rule, where "this workout" is the set's own workout, not the active one; otherwise 0. Sets that arrive together are added in `completedAt` order, so each one sees the sets before it.
- Offline sets pass the same validation as `completeSet`: reps 1 or more, weight 0 or more.
- An offline set that fails validation, or whose workout no longer exists on the phone, is dropped and logged, and its ID is still recorded so resends are ignored. The Watch can't start a workout while the phone is unreachable. A missing workout means it was deleted on the phone, by the user or by the forgotten-workout rule.
- The phone keeps the IDs of every offline set it has received, and ignores any incoming set whose UUID is already in history or in that list. Resending is always safe and a deleted set never comes back.
- A set that is ignored as a duplicate or dropped is still confirmed, once the history and received IDs are saved, so the Watch stops resending it.
- If the Watch disconnects mid-set: `beginSet` creates the set's UUID and sends it to the Watch. If the Watch finishes that set offline, it keeps that UUID. When the phone receives a set whose UUID matches its own set in progress, it cancels its copy and adds the Watch's. This means `LoggedSet` IDs are created in `beginSet`, not `completeSet`.
- Only one device drives a given set.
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

### ADR-016: Rep counter chosen per set

**Status:** Proposed (V0.2)

**Context:** The ViewModel takes one counter at launch, but a set may need the Watch or manual counting depending on the exercise and whether the Watch is reachable (ADR-009).

**Decision:** The ViewModel is given a function that returns the counter for a set, called in `beginSet` with the exercise. The composition root supplies the function: the Watch counter when it is reachable and the exercise can be counted from the wrist, otherwise `ManualRepCounter`. The ViewModel still sees only `RepCountingService`. This covers every set run on the phone, including Watch sets started from the Watch (ADR-015); offline Watch sets don't go through `beginSet`.

**Alternatives:**
- The ViewModel holds a Watch and a manual counter and picks: simple, but the ViewModel learns about concrete sources.
- A per-exercise "Count with Watch" setting: clear to the user, but no automatic fallback when the Watch disconnects. Can be added on top later.

**Consequences:** Fallback rules live in one place and can be tested without a Watch. A set keeps the counter it started with until it is completed or cancelled.

### ADR-017: Binary recording files with a JSON header

**Status:** Proposed (V0.2)

**Context:** Raw recordings become test fixtures and ML data, so changing their format later means converting all of them. The Watch writes about 100 samples a second and transfers each file after the set.

**Decision:**
- One file per recording, one recording per set, written once and never edited. The file starts with the header's length as an unsigned 32-bit little-endian integer, then the UTF-8 JSON header, then the samples. Labels are kept separately (ADR-022).
- The header holds facts known when recording: the format version, the recording ID (also the file name), the optional ID of the set it belongs to (none in recording mode), the exercise ID, the start date as an ISO 8601 UTC string, the nominal sample rate (100 Hz), the axis names and units, the wrist (`left` or `right`) and crown side (`left` or `right`), the Watch model identifier from `hw.machine`, and the app version.
- Each sample is a row of little-endian Float32 values: the timestamp in seconds since the recording started, always first and not listed in the header's axes, then 9 axes in header order: user acceleration x, y, z and gravity x, y, z in m/s², and rotation rate x, y, z in rad/s. CoreMotion samples are slightly irregular and sometimes dropped, so real timing is kept per sample rather than derived from the sample rate. Float32 timestamps stay precise to under a millisecond for recordings up to an hour.
- Values are converted to SI units when written (ADR-006): CoreMotion's user acceleration and gravity, both in g, are multiplied by 9.80665 to give m/s²; rotation rates are already in rad/s.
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

**Consequences:** About 4 KB a second, so a 40-second set is about 160 KB. Readers check the format version, like the workouts file (ADR-008). Reading and writing recordings is pure code in `WorkoutCore`, tested with `swift test`, and the Python reader checks the format independently.

### ADR-022: Recording transfer and storage

**Status:** Proposed (V0.2)

**Context:** Recordings are the test fixtures and the ML dataset, and a lost one can't be recorded again. `transferFile` is queued, the phone app may not be running, and the system deletes a received file as soon as the receive callback returns. In stage 1 the Watch app only records and labels sets; it doesn't log them.

**Decision:**
- One `HKWorkoutSession` runs for the whole gym visit, so the app stays in front and motion keeps flowing with the wrist down. Nothing is saved to Health. CoreMotion updates start and stop with each set.
- The exercise is picked from the built-in catalogue before Start. After Finish, the true rep count is entered with the crown, before the detected count is shown so it can't anchor the entry, with an optional "messy set" flag for anything outside a normal set (a bumped machine, a seat adjusted mid-set, Finish pressed late). Skip leaves the count empty.
- A recording stops itself after 10 minutes and is marked messy.
- Labels (format version, recording ID, true reps or none, messy) are kept in a local file next to the recording on the Watch and sent in the metadata of the recording's `transferFile`, never as a second transfer. A recording that was never labelled is sent with no true reps. The phone saves them as `<id>.labels.json` next to `<id>.bin`.
- The phone moves the received file out of the inbox synchronously inside `session(_:didReceive:)`, which runs off the main thread, with no hop to the main actor first. Only the confirmation and UI updates go to the main actor.
- A recording counts as saved when both `<id>.bin` and `<id>.labels.json` exist. An existing `.bin` is never overwritten; a resend writes only a missing labels file.
- Once a recording is saved, the phone confirms with `transferUserInfo`, whose queued delivery survives the Watch being out of reach. If the move or save fails, the error is logged and nothing is confirmed.
- The Watch deletes a recording and its labels file only when the confirmation arrives. On launch it resends every unconfirmed recording that isn't still in `outstandingFileTransfers`.
- Both messages carry a `type` (`recording` or `recordingSaved`) and a `version`, separate from the file format versions. An unrecognised message is logged and ignored, and ignored means never confirmed: the phone doesn't confirm an unknown recording message, so the Watch keeps the file and resends it after the phone app updates, and the Watch keeps the file if a `recordingSaved` is unknown.
- Both devices keep recordings in Application Support, never Documents. The phone keeps them until deleted by hand from a plain recordings list (Share, Delete, and Delete All with a warning that deletion is permanent), and includes them in device backups.

**Alternatives:**
- Delete on the Watch when the transfer finishes: simpler, but a file the phone failed to save is lost.
- `sendMessage` for the confirmation: immediate, but both apps must be reachable at that moment.
- Labels as a second transferred file: two files to transfer and keep together, the problem ADR-017 avoids.
- Labels entered on the Mac afterwards: no Watch UI, but counts are remembered hours later instead of seconds.
- Recordings excluded from backup: smaller backups, but a lost phone loses the dataset.
- A workout session per set: simpler state, but a start-up delay before every set and the app leaves the screen between sets.

**Consequences:** Recordings use the same confirm-then-delete rule as offline sets (ADR-015), so resending is always safe. The phone's receive code is a synchronous function tested with temporary files. The Watch keeps unconfirmed recordings with no size cap for now. Recordings of logged sets, and when they are deleted, are decided in stage 2.
