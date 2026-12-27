import SwiftUI

/// Shows why a set couldn't be saved, with Try Again, and Discard behind a confirmation.
struct FailedSaveView: View {
    let message: String
    /// What the lifter loses by discarding, shown in the confirmation.
    let discardWarning: String
    let tryAgain: () -> Void
    let discard: () -> Void

    @State private var isConfirmingDiscard = false

    var body: some View {
        ScrollView {
            Text("This set isn't saved")
            Button("Try Again", action: tryAgain)
            Button("Discard", role: .destructive) { isConfirmingDiscard = true }
            Text(message)
        }
        .confirmationDialog("Discard?", isPresented: $isConfirmingDiscard) {
            Button("Discard", role: .destructive, action: discard)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(discardWarning)
        }
    }
}

#Preview {
    FailedSaveView(
        message: "The recording couldn't be saved.",
        discardWarning: "This set's recording will be lost.",
        tryAgain: {},
        discard: {}
    )
}
