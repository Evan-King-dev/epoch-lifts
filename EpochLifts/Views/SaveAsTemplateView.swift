import SwiftUI
import WorkoutCore

/// The form for naming a template made from an ended workout. Closes once it is saved.
struct SaveAsTemplateView: View {
    var templateList: TemplateListViewModel
    let workout: Workout

    @State private var name = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                    .textInputAutocapitalization(.words)
                if let message = templateList.changeErrorMessage {
                    Text(message)
                }
                Button("Save template") {
                    if templateList.createTemplate(name: name, from: workout) {
                        dismiss()
                    }
                }
                .disabled(templateList.isNameEmpty(name))
            }
            .navigationTitle("Save as template")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            templateList.clearChangeError()
        }
        .onChange(of: name) {
            templateList.clearChangeError()
        }
    }
}

#Preview {
    let past = Workout(
        startedAt: .now.addingTimeInterval(-3_600),
        endedAt: .now,
        exercises: [LoggedExercise(exercise: ExerciseType.defaults[0])]
    )
    SaveAsTemplateView(
        templateList: TemplateListViewModel(storage: InMemoryTemplateStorage(), currentVersion: { $0 }),
        workout: past
    )
}
