import SwiftUI
import WorkoutCore

/// One exercise in the template form: its name, and whether it has its own rest or uses the
/// default one (ADR-018). Changes the draft only when a control is tapped, so a stored rest
/// outside the allowed range is shown limited to it but kept as it is (ADR-020).
struct TemplateExerciseRow: View {
    let name: String
    let entryID: UUID
    @Binding var draft: TemplateDraft

    /// The global duration: what applies without its own rest, and where its own rest starts.
    let defaultRestDuration: TimeInterval

    var body: some View {
        VStack(alignment: .leading) {
            Text(name)
            Toggle("Own rest time", isOn: hasOwnRest)
                .accessibilityLabel("Own rest time for \(name)")
            if let rest = draft.restToShow(for: entryID) {
                Stepper(value: ownRest(shown: rest), in: RestTimer.durationRange, step: RestTimer.durationStep) {
                    LabeledContent("Rest", value: restTimeText(rest))
                }
            } else {
                LabeledContent("Rest", value: "\(restTimeText(defaultRestDuration)) (default)")
            }
        }
    }

    private var hasOwnRest: Binding<Bool> {
        Binding(
            get: { draft.restToShow(for: entryID) != nil },
            set: { draft.setHasOwnRest($0, for: entryID, startingAt: defaultRestDuration) }
        )
    }

    /// The stepper's value, stored only on a tap.
    private func ownRest(shown rest: TimeInterval) -> Binding<TimeInterval> {
        Binding(
            get: { rest },
            set: { draft.setRest($0, for: entryID) }
        )
    }
}

#Preview {
    @Previewable @State var draft = TemplateDraft(template: WorkoutTemplate(
        name: "Push day",
        exercises: [
            TemplateExercise(exercise: ExerciseType.defaults[0], restDuration: 180),
            TemplateExercise(exercise: ExerciseType.defaults[1]),
        ]
    ))
    Form {
        ForEach(draft.exercises) { entry in
            TemplateExerciseRow(
                name: entry.exercise.name,
                entryID: entry.id,
                draft: $draft,
                defaultRestDuration: 120
            )
        }
    }
}
