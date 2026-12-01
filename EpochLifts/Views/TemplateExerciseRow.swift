import SwiftUI
import WorkoutCore

/// One exercise in the template form: its name, and whether it has its own rest or uses the
/// default one (ADR-018). Writes `restDuration` only when a control is tapped, so a stored
/// value outside the allowed range is shown limited to it but kept as it is (ADR-020).
struct TemplateExerciseRow: View {
    let name: String
    @Binding var restDuration: TimeInterval?

    /// The global duration: what applies without its own rest, and where its own rest starts.
    let defaultRestDuration: TimeInterval

    var body: some View {
        VStack(alignment: .leading) {
            Text(name)
            Toggle("Own rest time", isOn: hasOwnRest)
                .accessibilityLabel("Own rest time for \(name)")
            if let restDuration {
                Stepper(value: ownRest(stored: restDuration), in: RestTimer.durationRange, step: RestTimer.durationStep) {
                    LabeledContent("Rest", value: restTimeText(RestTimer.clampedDuration(restDuration)))
                }
            } else {
                LabeledContent("Rest", value: "\(restTimeText(defaultRestDuration)) (default)")
            }
        }
    }

    private var hasOwnRest: Binding<Bool> {
        Binding(
            get: { restDuration != nil },
            set: { restDuration = $0 ? defaultRestDuration : nil }
        )
    }

    /// The stepper's value. Limited to the allowed range for showing; stored only on a tap.
    private func ownRest(stored: TimeInterval) -> Binding<TimeInterval> {
        Binding(
            get: { RestTimer.clampedDuration(stored) },
            set: { restDuration = $0 }
        )
    }
}

#Preview {
    @Previewable @State var ownRest: TimeInterval? = 180
    @Previewable @State var noRest: TimeInterval?
    Form {
        TemplateExerciseRow(name: "Bench Press", restDuration: $ownRest, defaultRestDuration: 120)
        TemplateExerciseRow(name: "Squat", restDuration: $noRest, defaultRestDuration: 120)
    }
}
