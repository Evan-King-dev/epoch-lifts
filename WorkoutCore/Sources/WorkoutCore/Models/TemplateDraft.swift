import Foundation

/// Unsaved changes to a workout template, or a new template being made (ADR-020).
///
/// A value type with no storage. Entries are added, moved, dropped or given another rest but
/// never rebuilt, so they keep their IDs, exercise copies and any rest that wasn't changed.
public struct TemplateDraft: Equatable, Sendable {
    /// The template being changed, or `nil` for a new one.
    public let templateID: UUID?

    /// The name as typed. Cleaned and checked by `TemplateList` on save.
    public var name: String

    /// The entries in order, exactly as they will be saved.
    public private(set) var exercises: [TemplateExercise]

    /// - Parameter template: The template to change, kept exactly as it is, or `nil` for an
    ///   empty draft of a new one.
    public init(template: WorkoutTemplate?) {
        templateID = template?.id
        name = template?.name ?? ""
        exercises = template?.exercises ?? []
    }

    /// Whether the draft is complete enough to try saving: a name that isn't empty and at least
    /// one exercise. The other name rules are checked on save.
    public var isReadyToSave: Bool {
        !NameRules.isEmpty(name) && !exercises.isEmpty
    }

    /// An entry's own rest limited to the allowed range, for showing. The stored one doesn't change.
    /// - Returns: `nil` if the entry uses the global duration, or no entry has this ID.
    public func restToShow(for entryID: UUID) -> TimeInterval? {
        guard let index = entryIndex(id: entryID),
              let restDuration = exercises[index].restDuration
        else { return nil }
        return RestTimer.clampedDuration(restDuration)
    }

    // MARK: - Changing the entries

    /// Adds an exercise at the end as a new entry without its own rest.
    public mutating func addExercise(_ exercise: ExerciseType) {
        exercises.append(TemplateExercise(exercise: exercise))
    }

    /// Moves entries together, keeping their order, with the same offsets as SwiftUI's `onMove`.
    /// - Parameter destination: Where they go, as an index in the array before the move.
    public mutating func moveExercises(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        let moved = offsets.map { exercises[$0] }
        // Removing the moved entries shifts the destination by those that were before it.
        let movedFromBefore = offsets.filter { $0 < destination }.count
        removeExercises(atOffsets: offsets)
        exercises.insert(contentsOf: moved, at: destination - movedFromBefore)
    }

    /// Removes the entries at these offsets.
    public mutating func removeExercises(atOffsets offsets: IndexSet) {
        // Last first, so the remaining offsets stay correct.
        for offset in offsets.reversed() {
            exercises.remove(at: offset)
        }
    }

    /// Turns an entry's own rest on or off. Turning it on when it is already on does nothing,
    /// so a stored rest isn't replaced. Does nothing if no entry has this ID.
    /// - Parameter defaultRestDuration: The global duration, where its own rest starts.
    public mutating func setHasOwnRest(
        _ hasOwnRest: Bool,
        for entryID: UUID,
        startingAt defaultRestDuration: TimeInterval
    ) {
        guard let index = entryIndex(id: entryID) else { return }
        if !hasOwnRest {
            exercises[index].restDuration = nil
        } else if exercises[index].restDuration == nil {
            exercises[index].restDuration = defaultRestDuration
        }
    }

    /// Changes an entry's own rest. Does nothing if its own rest is off, or no entry has this ID.
    public mutating func setRest(_ restDuration: TimeInterval, for entryID: UUID) {
        guard let index = entryIndex(id: entryID), exercises[index].restDuration != nil else { return }
        exercises[index].restDuration = restDuration
    }

    // MARK: - Private

    private func entryIndex(id: UUID) -> Int? {
        exercises.firstIndex { $0.id == id }
    }
}
