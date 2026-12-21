import SwiftUI

/// "How many more could you do?": one tap answers and confirms the count. 4 means 4 or more.
struct ReserveButtons: View {
    let chosen: Int?
    let answer: (Int) -> Void

    #if os(watchOS)
    private let height: CGFloat = 36
    #else
    private let height: CGFloat = 44
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("How many more could you do?").font(.footnote).foregroundStyle(.secondary)
            HStack(spacing: 4) {
                ForEach(0...4, id: \.self) { reserve in
                    Button { answer(reserve) } label: {
                        Text(verbatim: reserve == 4 ? "4+" : String(reserve))
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: height)
                            .foregroundStyle(chosen == reserve ? Color.onDone : .primary)
                            .background(chosen == reserve ? Color.done : .raised, in: .rect(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(reserve == 4 ? Text("Reps left: 4 or more") : Text("Reps left: \(reserve)"))
                    .accessibilityAddTraits(chosen == reserve ? .isSelected : [])
                }
            }
        }
    }
}
