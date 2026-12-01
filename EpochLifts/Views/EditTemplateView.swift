import SwiftUI
import WorkoutCore

/// The form for editing a template, or creating one when `template` is `nil`. Works on a draft
/// that changes nothing until it is saved, then closes.
struct EditTemplateView: View {
    var templateList: TemplateListViewModel
    var exerciseCatalogue: ExerciseCatalogueViewModel
    let template: WorkoutTemplate?

    /// The global rest duration, shown for exercises without their own.
    let defaultRestDuration: TimeInterval

    @State private var name: String
    /// Entries of the template are moved, dropped or given another rest but never rebuilt, so
    /// they keep their IDs, exercise copies and any rest that wasn't changed (ADR-020).
    @State private var exercises: [TemplateExercise]
    @State private var isShowingExercisePicker = false
    @State private var isConfirmingDelete = false
    @Environment(\.dismiss) private var dismiss

    init(
        templateList: TemplateListViewModel,
        exerciseCatalogue: ExerciseCatalogueViewModel,
        template: WorkoutTemplate?,
        defaultRestDuration: TimeInterval
    ) {
        self.templateList = templateList
        self.exerciseCatalogue = exerciseCatalogue
        self.template = template
        self.defaultRestDuration = defaultRestDuration
        _name = State(initialValue: template?.name ?? "")
        _exercises = State(initialValue: template?.exercises ?? [])
    }

    var body: some View {
        NavigationStack {
            Form {
                StorageErrorSection(message: templateList.changeErrorMessage)

                Section("Name") {
                    TextField("Name", text: $name)
                        .textInputAutocapitalization(.words)
                }

                Section {
                    if exercises.isEmpty {
                        Text("Add at least one exercise to save the template.")
                    }
                    ForEach($exercises) { $entry in
                        TemplateExerciseRow(
                            name: templateList.currentExercise(of: entry).name,
                            restDuration: $entry.restDuration,
                            defaultRestDuration: defaultRestDuration
                        )
                    }
                    .onMove { exercises.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { exercises.remove(atOffsets: $0) }
                    Button("Add exercise") {
                        isShowingExercisePicker = true
                    }
                } header: {
                    Text("Exercises")
                } footer: {
                    Text("Touch and hold an exercise to move it. Swipe left to remove it.")
                }

                // One loaded with no exercises can't be saved as it is, so deleting is offered.
                if let template, template.exercises.isEmpty {
                    Section {
                        Button("Delete template", role: .destructive) {
                            isConfirmingDelete = true
                        }
                        .confirmationDialog(
                            "Delete this template?",
                            isPresented: $isConfirmingDelete,
                            titleVisibility: .visible
                        ) {
                            Button("Delete \(template.name)", role: .destructive) {
                                if templateList.deleteTemplate(id: template.id) {
                                    dismiss()
                                }
                            }
                        } message: {
                            Text("This can't be undone. Your workouts aren't affected.")
                        }
                    }
                }
            }
            .navigationTitle(template == nil ? "New template" : "Edit template")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if saveDraft() {
                            dismiss()
                        }
                    }
                    .disabled(!templateList.canSave(name: name, exercises: exercises))
                }
            }
        }
        // Only Cancel discards the draft, so a stray swipe can't.
        .interactiveDismissDisabled()
        .sheet(isPresented: $isShowingExercisePicker) {
            ExercisePickerView(exerciseCatalogue: exerciseCatalogue) { exercise in
                exercises.append(TemplateExercise(exercise: exercise))
                isShowingExercisePicker = false
            }
        }
        .onAppear {
            templateList.clearChangeError()
        }
        .onChange(of: name) {
            templateList.clearChangeError()
        }
        .onChange(of: exercises) {
            templateList.clearChangeError()
        }
    }

    /// Saves the draft as a new template, or to the one being edited. Returns whether it was saved.
    private func saveDraft() -> Bool {
        if let template {
            templateList.changeTemplate(id: template.id, name: name, exercises: exercises)
        } else {
            templateList.createTemplate(name: name, exercises: exercises)
        }
    }
}

#Preview("Edit") {
    EditTemplateView(
        templateList: TemplateListViewModel(storage: InMemoryTemplateStorage(), currentVersion: { $0 }),
        exerciseCatalogue: ExerciseCatalogueViewModel(storage: InMemoryExerciseStorage()),
        template: WorkoutTemplate(
            name: "Push day",
            exercises: ExerciseType.defaults.prefix(3).map { TemplateExercise(exercise: $0) }
        ),
        defaultRestDuration: RestTimer.defaultDuration
    )
}

#Preview("New") {
    EditTemplateView(
        templateList: TemplateListViewModel(storage: InMemoryTemplateStorage(), currentVersion: { $0 }),
        exerciseCatalogue: ExerciseCatalogueViewModel(storage: InMemoryExerciseStorage()),
        template: nil,
        defaultRestDuration: RestTimer.defaultDuration
    )
}

#Preview("Loaded with no exercises") {
    let empty = WorkoutTemplate(name: "Empty", exercises: [])
    EditTemplateView(
        templateList: TemplateListViewModel(storage: InMemoryTemplateStorage(templates: [empty]), currentVersion: { $0 }),
        exerciseCatalogue: ExerciseCatalogueViewModel(storage: InMemoryExerciseStorage()),
        template: empty,
        defaultRestDuration: RestTimer.defaultDuration
    )
}
