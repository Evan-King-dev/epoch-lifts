/// Every exercise the user can choose from, built-in and custom, and the rules for
/// creating, renaming, archiving and restoring custom ones (ADR-019).
///
/// A value type with no storage: callers save `customExercises` after a change. The name
/// rules are checked on create and rename only; loaded data is kept as-is.
public struct ExerciseCatalogue: Equatable, Sendable {
    /// Exercises that ship with the app. Never changed or saved.
    public let builtInExercises: [ExerciseType]

    /// The user's exercises in creation order, archived ones included.
    public private(set) var customExercises: [CustomExercise]

    /// - Parameter customExercises: Loaded custom exercises, kept exactly as given.
    public init(
        builtInExercises: [ExerciseType] = ExerciseType.defaults,
        customExercises: [CustomExercise] = []
    ) {
        self.builtInExercises = builtInExercises
        self.customExercises = customExercises
    }

    // MARK: - Reading

    /// Exercises to offer in the picker: built-ins, then custom exercises that aren't archived.
    public var availableExercises: [ExerciseType] {
        builtInExercises + activeCustomExercises
    }

    /// Custom exercises that aren't archived.
    public var activeCustomExercises: [ExerciseType] {
        customExercises.filter { !$0.isArchived }.map(\.exercise)
    }

    /// Custom exercises hidden from the picker.
    public var archivedExercises: [ExerciseType] {
        customExercises.filter(\.isArchived).map(\.exercise)
    }

    // MARK: - Changing custom exercises

    /// Adds a custom exercise with a new ID and the cleaned name.
    /// - Throws: `ExerciseNameError`, changing nothing, if the name is empty or already used.
    public mutating func create(name: String) throws(ExerciseNameError) -> ExerciseType {
        let exercise = ExerciseType.makeCustom(name: try validName(from: name))
        customExercises.append(CustomExercise(exercise: exercise))
        return exercise
    }

    /// Changes a custom exercise's name, archived or not. Copies in workouts keep the old name.
    /// - Returns: `false`, changing nothing, if no custom exercise has this ID.
    /// - Throws: `ExerciseNameError`, changing nothing, if the name is empty or another
    ///   exercise uses it.
    @discardableResult
    public mutating func rename(id: String, to name: String) throws(ExerciseNameError) -> Bool {
        guard let index = customExercises.firstIndex(where: { $0.id == id }) else { return false }
        customExercises[index].exercise.name = try validName(from: name, renamingID: id)
        return true
    }

    /// Hides a custom exercise from the picker. Workouts that use it are unaffected.
    /// - Returns: `false`, changing nothing, if no custom exercise with this ID can be archived.
    @discardableResult
    public mutating func archive(id: String) -> Bool {
        setArchived(true, id: id)
    }

    /// Shows an archived exercise in the picker again. Always allowed, even if its name is
    /// now used by another exercise.
    /// - Returns: `false`, changing nothing, if no archived exercise has this ID.
    @discardableResult
    public mutating func restore(id: String) -> Bool {
        setArchived(false, id: id)
    }

    // MARK: - Private

    private mutating func setArchived(_ isArchived: Bool, id: String) -> Bool {
        guard let index = customExercises.firstIndex(where: { $0.id == id }),
              customExercises[index].isArchived != isArchived
        else { return false }
        customExercises[index].isArchived = isArchived
        return true
    }

    /// The cleaned name, if no other exercise uses it.
    /// - Parameter renamingID: The exercise being renamed, which may keep its own name.
    private func validName(from typedName: String, renamingID: String? = nil) throws(ExerciseNameError) -> String {
        let name = Self.cleanedName(typedName)
        guard !name.isEmpty else { throw .empty }

        let key = Self.comparisonKey(for: name)
        func hasSameName(_ exercise: ExerciseType) -> Bool {
            exercise.id != renamingID && Self.comparisonKey(for: exercise.name) == key
        }
        if availableExercises.contains(where: hasSameName) {
            throw .alreadyUsed
        }
        if let archived = archivedExercises.first(where: hasSameName) {
            throw .usedByArchived(archived)
        }
        return name
    }

    /// Trims the ends and turns each run of whitespace into one space.
    private static func cleanedName(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Names with the same key are duplicates. `lowercased()` ignores the device language,
    /// so the answer is the same on every device.
    private static func comparisonKey(for name: String) -> String {
        cleanedName(name).lowercased()
    }
}

/// Why a custom exercise can't have a name (ADR-019).
public enum ExerciseNameError: Error, Equatable {
    /// Nothing is left after cleaning the name.
    case empty
    /// A built-in exercise or a custom one that isn't archived has this name.
    case alreadyUsed
    /// This archived exercise has the name, so it can be restored instead.
    case usedByArchived(ExerciseType)
}
