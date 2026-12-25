import SwiftUI

/// Minus and plus around a value. The system stepper is too tall for the small screens.
struct Adjuster: View {
    let value: Text
    let change: (Int) -> Void

    init(_ value: Text, change: @escaping (Int) -> Void) {
        self.value = value
        self.change = change
    }

    var body: some View {
        HStack {
            Button { change(-1) } label: { Image(systemName: "minus").font(.headline).frame(width: 40, height: 40).background(Color.raised, in: .circle) }
            value.lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
            Button { change(1) } label: { Image(systemName: "plus").font(.headline).frame(width: 40, height: 40).background(Color.raised, in: .circle) }
        }
        .buttonStyle(.plain)
        .background(Color.card, in: .capsule)
        .accessibilityElement()
        .accessibilityLabel(value)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: change(1)
            case .decrement: change(-1)
            @unknown default: break
            }
        }
    }
}
