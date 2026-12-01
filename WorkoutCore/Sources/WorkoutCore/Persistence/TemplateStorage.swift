/// Somewhere the workout templates are kept between app launches (ADR-020).
///
/// Implementations: `FileTemplateStorage` for the app,
/// `InMemoryTemplateStorage` for tests and previews.
/// This is the repository pattern, as in `WorkoutStorage`.
public protocol TemplateStorage {
    /// Returns every template in the user's order. Returns an empty list when nothing has been
    /// saved yet.
    /// Throws if saved data exists but cannot be read. Callers must not save over it in that case.
    /// Data from a newer version of the app throws `TemplateStorageError.unsupportedFormatVersion`.
    func loadTemplates() throws -> [WorkoutTemplate]

    /// Replaces the saved templates with `templates`.
    func saveTemplates(_ templates: [WorkoutTemplate]) throws
}

/// Errors specific to reading saved templates.
public enum TemplateStorageError: Error, Equatable {
    /// The file was written by a newer version of the app.
    case unsupportedFormatVersion(Int)
}
