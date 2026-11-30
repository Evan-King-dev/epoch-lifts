import Foundation

/// Every workout template and the rules for creating, renaming, changing and deleting them
/// (ADR-020).
///
/// A value type with no storage: callers save `templates` after a change. The rules are
/// checked on changes only; loaded data is kept as-is.
public struct TemplateList: Equatable, Sendable {
    /// All templates, in the user's order.
    public private(set) var templates: [WorkoutTemplate]

    /// - Parameter templates: Loaded templates, kept exactly as given.
    public init(templates: [WorkoutTemplate] = []) {
        self.templates = templates
    }

    /// Adds a template at the end, with a new ID and the cleaned name.
    /// - Throws: `TemplateError`, changing nothing, if the name is empty or already used, or
    ///   there are no exercises.
    public mutating func create(
        name: String,
        exercises: [TemplateExercise]
    ) throws(TemplateError) -> WorkoutTemplate {
        let newName = try validName(from: name)
        guard !exercises.isEmpty else { throw .noExercises }

        let template = WorkoutTemplate(name: newName, exercises: exercises)
        templates.append(template)
        return template
    }

    /// Changes a template's name.
    /// - Returns: `false`, changing nothing, if no template has this ID.
    /// - Throws: `TemplateError`, changing nothing, if the name is empty or another template
    ///   uses it.
    @discardableResult
    public mutating func rename(id: UUID, to name: String) throws(TemplateError) -> Bool {
        guard let index = templateIndex(id: id) else { return false }
        templates[index].name = try validName(from: name, renamingID: id)
        return true
    }

    /// Replaces a template's exercises.
    /// - Returns: `false`, changing nothing, if no template has this ID.
    /// - Throws: `TemplateError.noExercises`, changing nothing, if `exercises` is empty.
    @discardableResult
    public mutating func changeExercises(
        id: UUID,
        to exercises: [TemplateExercise]
    ) throws(TemplateError) -> Bool {
        guard let index = templateIndex(id: id) else { return false }
        guard !exercises.isEmpty else { throw .noExercises }
        templates[index].exercises = exercises
        return true
    }

    /// Removes a template permanently.
    /// - Returns: `false`, changing nothing, if no template has this ID.
    @discardableResult
    public mutating func delete(id: UUID) -> Bool {
        guard let index = templateIndex(id: id) else { return false }
        templates.remove(at: index)
        return true
    }

    // MARK: - Private

    private func templateIndex(id: UUID) -> Int? {
        templates.firstIndex { $0.id == id }
    }

    /// The cleaned name, if no other template uses it.
    /// - Parameter renamingID: The template being renamed, which may keep its own name.
    private func validName(from typedName: String, renamingID: UUID? = nil) throws(TemplateError) -> String {
        let name = NameRules.cleanedName(typedName)
        guard !name.isEmpty else { throw .emptyName }

        let key = NameRules.comparisonKey(for: name)
        let isUsed = templates.contains {
            $0.id != renamingID && NameRules.comparisonKey(for: $0.name) == key
        }
        guard !isUsed else { throw .nameAlreadyUsed }
        return name
    }
}

/// Why a template can't be created or changed (ADR-020).
public enum TemplateError: Error, Equatable {
    /// Nothing is left after cleaning the name.
    case emptyName
    /// Another template has this name.
    case nameAlreadyUsed
    /// A template needs at least one exercise.
    case noExercises
}
