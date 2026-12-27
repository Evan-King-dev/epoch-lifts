import SwiftUI

/// Asks for a finished set's true rep count, set with the crown, and whether the set was messy.
///
/// The count starts empty and Done stays off until one is chosen, so a stray tap can't save a
/// count nobody entered. Skip saves the set without a count.
struct RepEntryView: View {
    /// Whether the set was cut short, which also starts it as messy.
    let startsMessy: Bool
    /// Called once with the count, or `nil` for Skip, and the messy switch.
    let onSave: (_ trueReps: Int?, _ isMessy: Bool) -> Void

    @State private var trueReps: Int?
    @State private var isMessy: Bool
    @FocusState private var isPickerFocused: Bool

    init(startsMessy: Bool, onSave: @escaping (_ trueReps: Int?, _ isMessy: Bool) -> Void) {
        self.startsMessy = startsMessy
        self.onSave = onSave
        _isMessy = State(initialValue: startsMessy)
    }

    var body: some View {
        // Not a scroll view: the crown would scroll the screen instead of turning the count.
        VStack {
            if startsMessy {
                Text("Stopped early")
            }
            Picker("Reps", selection: $trueReps) {
                Text("--").tag(Int?.none)
                ForEach(0...100, id: \.self) { count in
                    Text("\(count)").tag(Int?.some(count))
                }
            }
            .pickerStyle(.wheel)
            // The crown turns the focused control.
            .focused($isPickerFocused)
            Toggle("Messy", isOn: $isMessy)
            HStack {
                Button("Skip") { onSave(nil, isMessy) }
                Button("Done") { onSave(trueReps, isMessy) }
                    .disabled(trueReps == nil)
            }
        }
        .onAppear { isPickerFocused = true }
    }
}

#Preview {
    RepEntryView(startsMessy: false) { _, _ in }
}
