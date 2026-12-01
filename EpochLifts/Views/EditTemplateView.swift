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

    @State private var draft: TemplateDraft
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
        _draft = State(initialValue: TemplateDraft(template: template))
    }

    var body: some View {
        NavigationStack {
            Form {
                StorageErrorSection(message: templateList.changeErrorMessage)

                Section("Name") {
                    TextField("Name", text: $draft.name)
                        .textInputAutocapitalization(.words)
                }

                Section {
                    if draft.exercises.isEmpty {
                        Text("Add at least one exercise to save the template.")
                    }
                    ForEach(draft.exercises) { entry in
                        TemplateExerciseRow(
                            name: templateList.currentExercise(of: entry).name,
                            entryID: entry.id,
                            draft: $draft,
                            defaultRestDuration: defaultRestDuration
                        )
                    }
                    .onMove { draft.moveExercises(fromOffsets: $0, toOffset: $1) }
                    .onDelete { draft.removeExercises(atOffsets: $0) }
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
                        if templateList.saveDraft(draft) {
                            dismiss()
                        }
                    }
                    .disabled(!templateList.canChangeTemplates || !draft.isReadyToSave)
                }
            }
        }
        // Only Cancel discards the draft, so a stray swipe can't.
        .interactiveDismissDisabled()
        .sheet(isPresented: $isShowingExercisePicker) {
            ExercisePickerView(exerciseCatalogue: exerciseCatalogue) { exercise in
                draft.addExercise(exercise)
                isShowingExercisePicker = false
            }
        }
        .onAppear {
            templateList.clearChangeError()
        }
        .onChange(of: draft) {
            templateList.clearChangeError()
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
