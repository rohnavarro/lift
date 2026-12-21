import Core
import SwiftUI

/// The review of yesterday's miss, required before the oath. Nothing unlocks until it is written.
// shortcut: a plain form until Kilo (front C) leads the review as a chat; then this opens Kilo instead.
struct MissReviewView: View {
    let day: String
    let onDone: () -> Void

    @State private var triggers = ""
    @State private var whatHappened = ""
    @State private var plan = ""

    private var complete: Bool {
        [triggers, whatHappened, plan].allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Yesterday's miss").font(.largeTitle.bold())
                    Text("Write it down before the oath. Nothing unlocks until you do.").foregroundStyle(.secondary)
                }
                field("What pulled you away?", text: $triggers, id: "review-triggers")
                field("What happened?", text: $whatHappened, id: "review-what")
                field("Your plan so today goes differently", text: $plan, id: "review-plan")
                Button("Save") {
                    WakeShared.store.recordReview(
                        MissReview(triggers: triggers, whatHappened: whatHappened, plan: plan, at: .now), on: day)
                    onDone()
                }
                .buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
                .disabled(!complete)
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.black.ignoresSafeArea())
        .interactiveDismissDisabled()
    }

    private func field(_ title: LocalizedStringKey, text: Binding<String>, id: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            TextField(title, text: text, axis: .vertical)
                .lineLimit(2...5)
                .padding(12)
                .background(Color.card, in: .rect(cornerRadius: 14))
                .accessibilityIdentifier(id)
        }
    }
}
