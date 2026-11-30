/// Keeps workout templates in memory only. Used for tests and SwiftUI previews.
public final class InMemoryTemplateStorage: TemplateStorage {
    private var templates: [WorkoutTemplate]

    public init(templates: [WorkoutTemplate] = []) {
        self.templates = templates
    }

    public func loadTemplates() -> [WorkoutTemplate] {
        templates
    }

    public func saveTemplates(_ templates: [WorkoutTemplate]) {
        self.templates = templates
    }
}
