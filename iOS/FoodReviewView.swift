import Core
import SwiftUI
import UIKit

/// A photo or a description on its way to the server.
struct ReviewInput: Hashable {
    let id = UUID()
    var text: String?
    var image: UIImage?

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// What the AI saw, to fix before logging: names, amounts, items it got wrong.
struct FoodReviewView: View {
    let input: ReviewInput
    @Binding var meal: Meal
    /// Called after logging; closes the whole add flow.
    let finish: () -> Void
    @Environment(Nutrition.self) private var nutrition
    @State private var phase = Phase.loading
    @State private var drafts: [Nutrition.Draft] = []
    @State private var note: String?
    @State private var edited: Nutrition.Draft?

    init(input: ReviewInput, meal: Binding<Meal>, finish: @escaping () -> Void) {
        self.input = input
        _meal = meal
        self.finish = finish
    }

    private enum Phase {
        case loading, ready
        case failed(Error)
    }

    var body: some View {
        Group {
            switch phase {
            case .loading: loading
            case .failed(let error): failure(error)
            case .ready: list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if let image = input.image {
                Image(uiImage: image).resizable().scaledToFill()
                    .blur(radius: 30)
                    .overlay(Color.screen.opacity(isReady ? 0.92 : 0.55))
                    .ignoresSafeArea()
            } else {
                Backdrop(subject: .food).ignoresSafeArea()
            }
        }
        .navigationTitle("Review")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if case .loading = phase { await run() }
        }
        .sheet(item: $edited) { draft in
            NavigationStack {
                AmountEditor(food: draft.entry.food, grams: draft.entry.grams, portion: draft.entry.portion, action: "Done") { grams, portion in
                    guard let index = drafts.firstIndex(where: { $0.id == draft.id }) else { return }
                    drafts[index].entry.grams = grams
                    drafts[index].entry.portion = portion
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var isReady: Bool {
        if case .ready = phase { return true }
        return false
    }

    private var loading: some View {
        VStack(spacing: 16) {
            Mascot(mood: .waiting).frame(height: 56)
            ProgressView().controlSize(.large)
            (input.image == nil ? Text("Reading your meal…") : Text("Looking at your plate…")).font(.headline)
            Text("This takes a few seconds.").font(.subheadline).foregroundStyle(.secondary)
        }
        .padding()
        .accessibilityElement(children: .combine)
    }

    private func failure(_ error: Error) -> some View {
        let offline = (error as? FoodAPI.Failure).map { if case .offline = $0 { true } else { false } } ?? false
        return ContentUnavailableView {
            Label(offline ? "No signal" : "Couldn't estimate", systemImage: offline ? "wifi.slash" : "exclamationmark.triangle")
        } description: {
            Text(foodMessage(error))
            // What was typed is still here for the next try.
            if let text = input.text { Text(verbatim: "“\(text)”") }
        } actions: {
            // Without a server, trying again can't help: the message says where to add it.
            let needsServer = (error as? FoodAPI.Failure).map { if case .noServer = $0 { true } else { false } } ?? false
            if !needsServer {
                Button("Try again") { Task { await run() } }.buttonStyle(PillButtonStyle(isPrimary: true))
            }
        }
    }

    private var list: some View {
        List {
            Group {
                NutrientSummary(nutrients: drafts.map(\.entry.nutrients).reduce(Nutrients.zero, +))
                    .listRowSeparator(.hidden)
                if let note {
                    Label(note, systemImage: "exclamationmark.bubble.fill")
                        .foregroundStyle(Color.partial)
                        .listRowSeparator(.hidden)
                }
                Picker("Meal", selection: $meal) {
                    ForEach(Meal.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden)
                ForEach($drafts) { $draft in
                    DraftRow(draft: $draft) { edited = draft }
                }
                .onDelete { drafts.remove(atOffsets: $0) }
                (drafts.isEmpty ? Text("Nothing left to add.") : Text("Swipe to remove an item."))
                    .font(.footnote).foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            }
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { addAll }
    }

    private var addAll: some View {
        Button("Add all") {
            let at = nutrition.time(for: meal)
            nutrition.add(drafts.map {
                var entry = $0.entry
                entry.meal = meal
                entry.at = at
                return entry
            })
            finish()
        }
        .buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
        .disabled(drafts.isEmpty)
        .padding()
        .sensoryFeedback(.success, trigger: drafts.count) { old, new in old == 0 && new > 0 }
    }

    private func run() async {
        phase = .loading
        do {
            let result = try await nutrition.estimate(text: input.text, image: input.image, meal: meal)
            drafts = result.drafts
            note = result.note
            phase = .ready
        } catch {
            phase = .failed(error)
        }
    }
}

private struct DraftRow: View {
    @Binding var draft: Nutrition.Draft
    let editAmount: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Name", text: $draft.entry.food.name).font(.headline)
            Button(action: editAmount) {
                HStack(spacing: 6) {
                    Text(verbatim: draft.entry.amount).font(.footnote)
                    Image(systemName: "chevron.right").font(.caption2)
                    Spacer(minLength: 8)
                    Text(verbatim: "\(Int(draft.entry.nutrients.kcal.rounded())) kcal").font(.figure(.title3))
                    MacroText(nutrients: draft.entry.nutrients).font(.footnote)
                }
                .foregroundStyle(.secondary)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Change the amount")
            if draft.isUnsure {
                Label("Not sure about this one: check it", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(Color.partial)
            }
        }
        .padding(.vertical, 4)
    }
}
