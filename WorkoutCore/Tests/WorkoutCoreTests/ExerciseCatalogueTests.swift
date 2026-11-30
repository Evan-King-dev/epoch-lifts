import Testing
import WorkoutCore

private let bench = ExerciseType(id: "bench-press", name: "Bench Press")
private let hackSquat = ExerciseType(id: "custom-hack-squat", name: "Hack Squat")
private let cableRow = ExerciseType(id: "custom-cable-row", name: "Cable Row")

/// One built-in exercise, one active custom exercise and one archived one.
private func makeCatalogue() -> ExerciseCatalogue {
    ExerciseCatalogue(
        builtInExercises: [bench],
        customExercises: [
            CustomExercise(exercise: hackSquat),
            CustomExercise(exercise: cableRow, isArchived: true),
        ]
    )
}

struct ExerciseCatalogueTests {

    // MARK: - Init and lists

    @Test func usesDefaultsWithNoCustomExercises() {
        let catalogue = ExerciseCatalogue()
        #expect(catalogue.availableExercises == ExerciseType.defaults)
        #expect(catalogue.customExercises.isEmpty)
        #expect(catalogue.archivedExercises.isEmpty)
    }

    @Test func listsSplitByArchived() {
        let catalogue = makeCatalogue()
        #expect(catalogue.availableExercises == [bench, hackSquat])
        #expect(catalogue.activeCustomExercises == [hackSquat])
        #expect(catalogue.archivedExercises == [cableRow])
    }

    /// The name rules are never checked on load (ADR-019).
    @Test func initKeepsLoadedExercisesAsIs() {
        let loaded = [
            CustomExercise(exercise: ExerciseType(id: "custom-a", name: "bench press")),
            CustomExercise(exercise: ExerciseType(id: "custom-b", name: "  Bench  Press ")),
            CustomExercise(exercise: ExerciseType(id: "custom-c", name: "")),
        ]
        let catalogue = ExerciseCatalogue(builtInExercises: [bench], customExercises: loaded)
        #expect(catalogue.customExercises == loaded)
    }

    // MARK: - Current version

    /// Built-in, active and archived exercises, each held under an older name.
    @Test(arguments: [bench, hackSquat, cableRow])
    func currentVersionHasTheCatalogueName(exercise: ExerciseType) {
        let older = ExerciseType(id: exercise.id, name: "Older Name")
        #expect(makeCatalogue().currentVersion(of: older) == exercise)
    }

    @Test func currentVersionFollowsARename() throws {
        var catalogue = makeCatalogue()
        try catalogue.rename(id: hackSquat.id, to: "Pendulum Squat")
        #expect(catalogue.currentVersion(of: hackSquat).name == "Pendulum Squat")
    }

    /// The name matches a built-in exercise, so this also checks that only IDs are compared.
    @Test func currentVersionReturnsUnknownExerciseAsIs() {
        let unknown = ExerciseType(id: "custom-unknown", name: "Bench Press")
        #expect(makeCatalogue().currentVersion(of: unknown) == unknown)
    }

    // MARK: - Create

    @Test func createAddsActiveExerciseAtEnd() throws {
        var catalogue = makeCatalogue()
        let created = try catalogue.create(name: "Leg Press")
        #expect(created.name == "Leg Press")
        #expect(created.id.hasPrefix("custom-"))
        #expect(catalogue.customExercises.map(\.id) == [hackSquat.id, cableRow.id, created.id])
        #expect(catalogue.customExercises.last == CustomExercise(exercise: created))
        #expect(catalogue.availableExercises.last == created)
    }

    @Test(arguments: ["  Smith Squat  ", "Smith   Squat", "\tSmith\nSquat\n", "Smith\u{00A0}Squat"])
    func createCleansName(typed: String) throws {
        var catalogue = makeCatalogue()
        let created = try catalogue.create(name: typed)
        #expect(created.name == "Smith Squat")
    }

    @Test func createKeepsCapitalsAsTyped() throws {
        var catalogue = makeCatalogue()
        let created = try catalogue.create(name: "smITH squat")
        #expect(created.name == "smITH squat")
    }

    @Test(arguments: ["", "   ", "\n\t"])
    func createRejectsEmptyName(typed: String) {
        var catalogue = makeCatalogue()
        #expect(throws: ExerciseNameError.empty) { try catalogue.create(name: typed) }
        #expect(catalogue == makeCatalogue())
    }

    @Test(arguments: ["Bench Press", "bench press", " BENCH   PRESS ", "Hack Squat", "hack  squat"])
    func createRejectsBuiltInAndActiveNames(typed: String) {
        var catalogue = makeCatalogue()
        #expect(throws: ExerciseNameError.alreadyUsed) { try catalogue.create(name: typed) }
        #expect(catalogue == makeCatalogue())
    }

    @Test(arguments: ["Cable Row", "cable  row "])
    func createReportsArchivedMatch(typed: String) {
        var catalogue = makeCatalogue()
        #expect(throws: ExerciseNameError.usedByArchived(cableRow)) { try catalogue.create(name: typed) }
        #expect(catalogue == makeCatalogue())
    }

    /// A later release can add a built-in with an archived exercise's name. The name is
    /// already in the picker, so restoring isn't offered.
    @Test func availableMatchWinsOverArchivedMatch() {
        var catalogue = ExerciseCatalogue(
            builtInExercises: [bench],
            customExercises: [
                CustomExercise(exercise: ExerciseType(id: "custom-bench", name: "Bench Press"), isArchived: true),
            ]
        )
        #expect(throws: ExerciseNameError.alreadyUsed) { try catalogue.create(name: "Bench Press") }
    }

    /// Loaded names are kept as-is, so one that was never cleaned must still match.
    @Test func loadedNamesAreCleanedBeforeComparing() {
        var catalogue = ExerciseCatalogue(
            builtInExercises: [],
            customExercises: [CustomExercise(exercise: ExerciseType(id: "custom-a", name: " Hack  Squat "))]
        )
        #expect(throws: ExerciseNameError.alreadyUsed) { try catalogue.create(name: "Hack Squat") }
    }

    @Test func accentsCountAsDifferent() throws {
        var catalogue = makeCatalogue()
        let created = try catalogue.create(name: "H\u{00E4}ck Squat")
        #expect(created.name == "H\u{00E4}ck Squat")
    }

    // MARK: - Rename

    @Test func renameChangesNameOnly() throws {
        var catalogue = makeCatalogue()
        let didRename = try catalogue.rename(id: hackSquat.id, to: "  Pendulum   Squat ")
        #expect(didRename)
        #expect(catalogue.customExercises == [
            CustomExercise(exercise: ExerciseType(id: hackSquat.id, name: "Pendulum Squat")),
            CustomExercise(exercise: cableRow, isArchived: true),
        ])
    }

    @Test(arguments: ["hack squat", "Hack Squat", "HACK SQUAT"])
    func renameSkipsItsOwnName(typed: String) throws {
        var catalogue = makeCatalogue()
        let didRename = try catalogue.rename(id: hackSquat.id, to: typed)
        #expect(didRename)
        #expect(catalogue.customExercises.first?.exercise.name == typed)
    }

    @Test func renameArchivedSkipsItsOwnName() throws {
        var catalogue = makeCatalogue()
        let didRename = try catalogue.rename(id: cableRow.id, to: "CABLE ROW")
        #expect(didRename)
        #expect(catalogue.archivedExercises == [ExerciseType(id: cableRow.id, name: "CABLE ROW")])
    }

    @Test func renameArchivedKeepsItArchived() throws {
        var catalogue = makeCatalogue()
        let didRename = try catalogue.rename(id: cableRow.id, to: "Seated Row")
        #expect(didRename)
        #expect(catalogue.archivedExercises == [ExerciseType(id: cableRow.id, name: "Seated Row")])
    }

    @Test func renameRejectsEmptyName() {
        var catalogue = makeCatalogue()
        #expect(throws: ExerciseNameError.empty) { try catalogue.rename(id: hackSquat.id, to: "  ") }
        #expect(catalogue == makeCatalogue())
    }

    @Test func renameRejectsBuiltInName() {
        var catalogue = makeCatalogue()
        #expect(throws: ExerciseNameError.alreadyUsed) {
            try catalogue.rename(id: hackSquat.id, to: "bench press")
        }
        #expect(catalogue == makeCatalogue())
    }

    @Test func renameRejectsActiveName() {
        var catalogue = makeCatalogue()
        #expect(throws: ExerciseNameError.alreadyUsed) {
            try catalogue.rename(id: cableRow.id, to: "hack squat")
        }
        #expect(catalogue == makeCatalogue())
    }

    @Test func renameReportsArchivedMatch() {
        var catalogue = makeCatalogue()
        #expect(throws: ExerciseNameError.usedByArchived(cableRow)) {
            try catalogue.rename(id: hackSquat.id, to: "cable row")
        }
        #expect(catalogue == makeCatalogue())
    }

    @Test(arguments: [bench.id, "custom-unknown"])
    func renameIgnoresBuiltInAndUnknownIDs(id: String) throws {
        var catalogue = makeCatalogue()
        let didRename = try catalogue.rename(id: id, to: "Pendulum Squat")
        #expect(!didRename)
        #expect(catalogue == makeCatalogue())
    }

    @Test func renameFreesTheOldName() throws {
        var catalogue = makeCatalogue()
        try catalogue.rename(id: hackSquat.id, to: "Pendulum Squat")
        let created = try catalogue.create(name: "Hack Squat")
        #expect(created.id != hackSquat.id)
    }

    // MARK: - Archive and restore

    @Test func archiveHidesExerciseAndKeepsItsPlace() {
        var catalogue = makeCatalogue()
        let didArchive = catalogue.archive(id: hackSquat.id)
        #expect(didArchive)
        #expect(catalogue.availableExercises == [bench])
        #expect(catalogue.archivedExercises == [hackSquat, cableRow])
    }

    @Test func archiveThenRestoreChangesNothing() {
        var catalogue = makeCatalogue()
        catalogue.archive(id: hackSquat.id)
        catalogue.restore(id: hackSquat.id)
        #expect(catalogue == makeCatalogue())
    }

    @Test func restoreKeepsID() {
        var catalogue = makeCatalogue()
        let didRestore = catalogue.restore(id: cableRow.id)
        #expect(didRestore)
        #expect(catalogue.availableExercises == [bench, hackSquat, cableRow])
    }

    /// A later release may add a built-in with the same name. Restore must still work.
    @Test func restoreNeverChecksTheName() {
        let archived = ExerciseType(id: "custom-bench", name: "Bench Press")
        var catalogue = ExerciseCatalogue(
            builtInExercises: [bench],
            customExercises: [CustomExercise(exercise: archived, isArchived: true)]
        )
        catalogue.restore(id: archived.id)
        #expect(catalogue.availableExercises == [bench, archived])
    }

    @Test(arguments: [bench.id, "custom-unknown"])
    func archiveAndRestoreIgnoreBuiltInAndUnknownIDs(id: String) {
        var catalogue = makeCatalogue()
        let didArchive = catalogue.archive(id: id)
        let didRestore = catalogue.restore(id: id)
        #expect(!didArchive)
        #expect(!didRestore)
        #expect(catalogue == makeCatalogue())
    }

    @Test func archiveAndRestoreReportNoChange() {
        var catalogue = makeCatalogue()
        let didArchive = catalogue.archive(id: cableRow.id)
        let didRestore = catalogue.restore(id: hackSquat.id)
        #expect(!didArchive)
        #expect(!didRestore)
        #expect(catalogue == makeCatalogue())
    }
}
