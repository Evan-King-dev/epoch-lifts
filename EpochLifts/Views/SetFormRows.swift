import SwiftUI
import WorkoutCore

/// The weight and reps boxes, any error message and the save and cancel buttons, shared by
/// logging a set and editing a saved one. Place inside a `List` or `Form`.
struct SetFormRows: View {
    @Binding var draft: SetDraft
    let saveTitle: String
    let cancelTitle: String
    let onSave: @MainActor () -> Void
    let onCancel: @MainActor () -> Void

    var body: some View {
        LabeledContent("Weight (lb)") {
            TextField("0", text: $draft.weightText)
                .keyboardType(.decimalPad)
        }
        LabeledContent("Reps") {
            TextField("0", text: $draft.repsText)
                .keyboardType(.numberPad)
        }
        if let message = draft.errorMessage {
            Text(message)
        }
        Button(saveTitle, action: onSave)
        Button(cancelTitle, action: onCancel)
    }
}

#Preview {
    @Previewable @State var draft = SetDraft(weightText: "135", repsText: "5")
    Form {
        SetFormRows(draft: $draft, saveTitle: "Save set", cancelTitle: "Cancel set", onSave: {}, onCancel: {})
    }
}
