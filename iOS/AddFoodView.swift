import Core
import SwiftUI

/// Search first, with the usual foods one tap away; photo, barcode and a description for the rest.
struct AddFoodView: View {
    @Environment(Nutrition.self) private var nutrition
    @Environment(\.dismiss) private var dismiss
    @State private var meal: Meal
    @State private var query = ""
    @State private var results: [Food] = []
    /// The query `results` answers, so "nothing found" doesn't flash before the search ran.
    @State private var searched = ""
    @FocusState private var searching: Bool
    @State private var picked: Picked?
    @State private var review: ReviewInput?
    @State private var takesPhoto = false
    @State private var scans = false
    @State private var describes = false
    @State private var looksUp = false
    @State private var added: Added?
    @State private var message: LocalizedStringKey?

    /// A food on its way to the amount editor.
    struct Picked: Hashable {
        var food: Food
        var grams: Double?
        var portion: Portion?
    }

    /// The last quick add, which the toast can undo.
    struct Added: Equatable {
        let id = UUID()
        let name: String
        let entries: [UUID]
    }

    init(meal: Meal) {
        _meal = State(initialValue: meal)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("Meal", selection: $meal) {
                        ForEach(Meal.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    searchField
                    if query.isEmpty {
                        shortcuts
                        usualFoods
                    } else {
                        searchResults
                    }
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .screen(.food)
            .navigationTitle("Add food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .overlay(alignment: .bottom) { toast }
            .overlay { if looksUp { ProgressView().controlSize(.large).padding(24).surface() } }
            .animation(.snappy, value: added)
            .sensoryFeedback(.success, trigger: added) { _, new in new != nil }
            .task { searching = true }
            .task(id: "\(query)|\(meal.rawValue)|\(nutrition.catalog == nil)") {
                guard !query.isEmpty else {
                    (results, searched) = ([], "")
                    return
                }
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                let found = await nutrition.search(query, meal: meal)
                guard !Task.isCancelled else { return }
                (results, searched) = (found, query)
            }
            .navigationDestination(item: $picked) { picked in
                AmountEditor(food: picked.food, grams: picked.grams, portion: picked.portion) { grams, portion in
                    add(picked.food, grams: grams, portion: portion)
                }
            }
            .navigationDestination(item: $review) { input in
                FoodReviewView(input: input, meal: $meal) { dismiss() }
            }
            .fullScreenCover(isPresented: $takesPhoto) {
                MealCameraView { image in
                    takesPhoto = false
                    review = ReviewInput(image: image)
                } onClose: {
                    takesPhoto = false
                }
            }
            .sheet(isPresented: $scans) {
                BarcodeScannerView { code in
                    scans = false
                    Task { await lookUp(code) }
                }
            }
            .sheet(isPresented: $describes) {
                DescribeSheet { text in
                    describes = false
                    review = ReviewInput(text: text)
                }
            }
            .messageAlert($message)
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search foods", text: $query)
                .focused($searching)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 48)
        .background(Color.raised, in: .capsule)
    }

    private var shortcuts: some View {
        HStack(spacing: 8) {
            Shortcut(title: "Photo", systemImage: "camera.fill") { takesPhoto = true }
            Shortcut(title: "Barcode", systemImage: "barcode.viewfinder") { scans = true }
            Shortcut(title: "Describe", systemImage: "text.bubble.fill") { describes = true }
        }
    }

    @ViewBuilder private var usualFoods: some View {
        let usual = nutrition.usual(for: meal)
        if usual.isEmpty {
            Text("Search, or take a photo of your plate. What you log often shows up here, one tap away.")
                .font(.subheadline).foregroundStyle(.secondary)
        } else {
            Text("Your usual").font(.title3.bold()).padding(.top, 4)
            LazyVStack(spacing: 0) {
                ForEach(Array(usual.enumerated()), id: \.element.food.id) { index, item in
                    if index > 0 { Divider() }
                    FoodRow(food: item.food, amount: Amount.text(grams: item.grams, portion: item.portion), grams: item.grams) {
                        picked = Picked(food: item.food, grams: item.grams, portion: item.portion)
                    } quickAdd: {
                        add(item.food, grams: item.grams, portion: item.portion)
                    }
                }
            }
        }
    }

    @ViewBuilder private var searchResults: some View {
        if results.isEmpty, searched != query {
            EmptyView()
        } else if results.isEmpty {
            Text("Never heard of it. Describe it and I'll count it.").font(.kilo(.title3))
            Button { describes = true } label: { Label("Describe it", systemImage: "text.bubble") }
                .buttonStyle(PillButtonStyle(isPrimary: true))
        } else {
            let usual = nutrition.usual(for: meal)
            LazyVStack(spacing: 0) {
                ForEach(results) { food in
                    // The usual amount when there is one, else the first household measure, else 100 g.
                    let known = usual.first { $0.food.id == food.id }
                    let portion = known?.portion ?? (known == nil ? food.portions.first : nil)
                    let grams = known?.grams ?? portion?.grams ?? 100
                    if food.id != results.first?.id { Divider() }
                    FoodRow(food: food, amount: Amount.text(grams: grams, portion: portion), grams: grams) {
                        picked = Picked(food: food)
                    } quickAdd: {
                        add(food, grams: grams, portion: portion)
                    }
                }
            }
        }
    }

    @ViewBuilder private var toast: some View {
        if let added {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.done)
                Text("Added \(added.name)").lineLimit(1)
                Spacer(minLength: 0)
                Button("Undo") {
                    nutrition.remove(added.entries)
                    self.added = nil
                }
                .font(.headline)
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 52)
            .background(Color.raised, in: .capsule)
            .padding()
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: added.id) {
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { self.added = nil }
            }
        }
    }

    private func add(_ food: Food, grams: Double, portion: Portion?) {
        let entry = FoodEntry(food: food, grams: grams, portion: portion, meal: meal, at: nutrition.time(for: meal))
        nutrition.add([entry])
        added = Added(name: food.name, entries: [entry.id])
        query = ""
    }

    private func lookUp(_ code: String) async {
        looksUp = true
        defer { looksUp = false }
        do {
            if let food = try await nutrition.food(barcode: code) {
                picked = Picked(food: food)
            } else {
                message = "This barcode isn't known yet. Search for the food, or describe it."
            }
        } catch {
            message = foodMessage(error)
        }
    }
}

private struct Shortcut: View {
    let title: LocalizedStringKey
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Subject.food.deep, in: .capsule)
        }
        .buttonStyle(.plain)
    }
}

/// A food in a list: tap the name to pick the amount, tap + to log it as shown.
private struct FoodRow: View {
    let food: Food
    let amount: String
    let grams: Double
    let open: () -> Void
    let quickAdd: () -> Void

    var body: some View {
        let kcal = Int(food.nutrients(grams: grams).kcal.rounded())
        let detail = ([food.brand, amount, "\(kcal) kcal"] as [String?]).compactMap { $0 }.joined(separator: " · ")
        HStack(spacing: 8) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(food.name).font(.body).lineLimit(2)
                    Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Button(action: quickAdd) {
                Image(systemName: "plus").font(.title3.weight(.semibold)).foregroundStyle(Color.food)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Add \(food.name), \(amount)"))
        }
        .padding(.vertical, 8)
    }
}

/// How much: a household measure times a count, or grams. The numbers follow as it changes.
struct AmountEditor: View {
    let food: Food
    let action: LocalizedStringKey
    let done: (Double, Portion?) -> Void
    @State private var portion: Portion?
    @State private var count: Double
    @State private var grams: Double
    @Environment(\.dismiss) private var dismiss

    /// Without grams, starts at the food's first measure, or 100 g.
    init(food: Food, grams: Double? = nil, portion: Portion? = nil, action: LocalizedStringKey = "Add", done: @escaping (Double, Portion?) -> Void) {
        self.food = food
        self.action = action
        self.done = done
        let portion = (grams == nil ? food.portions.first : portion).flatMap { $0.grams > 0 ? $0 : nil }
        let total = grams ?? portion?.grams ?? 100
        _portion = State(initialValue: portion)
        _count = State(initialValue: portion.map { total / $0.grams } ?? 1)
        _grams = State(initialValue: total)
    }

    private var total: Double { portion.map { $0.grams * count } ?? grams }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(food.name).font(.title2.bold())
                    if let brand = food.brand { Text(brand).foregroundStyle(.secondary) }
                }
                NutrientSummary(nutrients: food.nutrients(grams: total))
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(food.portions.filter { $0.grams > 0 }, id: \.self) { option in
                            Chip(text: option.label, selected: portion == option) { choose(option) }
                        }
                        Chip(text: "g", selected: portion == nil) { choose(nil) }
                    }
                }
                .scrollIndicators(.hidden)
                if portion != nil {
                    HStack(spacing: 8) {
                        ForEach([0.5, 1, 1.5, 2] as [Double], id: \.self) { times in
                            Chip(text: Amount.count(times), selected: abs(count - times) < 0.01) { count = times }
                        }
                    }
                    Stepper(value: $count, in: 0.5...50, step: 0.5) {
                        Text(verbatim: Amount.text(grams: total, portion: portion)).font(.headline).monospacedDigit()
                    }
                } else {
                    HStack {
                        AmountField(title: "Grams", value: $grams).font(.figure(.title))
                        Text(verbatim: "g").font(.title3).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16).frame(minHeight: 56)
                    .background(Color.raised, in: .rect(cornerRadius: 16))
                    HStack(spacing: 8) {
                        ForEach([50, 100, 150, 200] as [Double], id: \.self) { value in
                            Chip(text: "\(Int(value)) g", selected: grams == value) { grams = value }
                        }
                    }
                }
            }
            .padding()
        }
        .screen(.food)
        .safeAreaInset(edge: .bottom) {
            Button {
                done(total, portion)
                dismiss()
            } label: {
                Text(action)
            }
            .buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
            .disabled(total <= 0)
            .padding()
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }

    /// Keeps about the same amount when switching measure.
    private func choose(_ option: Portion?) {
        let current = total
        if let option {
            count = max(0.5, (current / option.grams * 2).rounded() / 2)
        } else {
            grams = current.rounded()
        }
        portion = option
    }
}

private struct Chip: View {
    let text: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: text).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).frame(minWidth: 44, minHeight: 40)
                .foregroundStyle(selected ? Color.onPlate : .primary)
                .background(selected ? Color.plate : .raised, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Calories huge, the macros under them; they roll as the amount changes.
struct NutrientSummary: View {
    let nutrients: Nutrients
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: "\(Int(nutrients.kcal.rounded()))").font(.poster(88)).contentTransition(.numericText())
                Text(verbatim: "kcal").font(.headline).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 28) {
                part("Protein", nutrients.protein)
                part("Carbs", nutrients.carbs)
                part("Fat", nutrients.fat)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Motion.still(reduceMotion) ? nil : .snappy, value: nutrients)
    }

    private func part(_ title: LocalizedStringKey, _ grams: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "\(Int(grams.rounded())) g").font(.figure(.title2)).contentTransition(.numericText())
            Text(title).font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct DescribeSheet: View {
    let submit: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Rice, beans and a steak", text: $text, axis: .vertical)
                    .lineLimit(3...8)
                    .focused($focused)
                    .padding(14)
                    .background(Color.raised, in: .rect(cornerRadius: 16))
                Text("Say what and how much, as you would tell a friend.").font(.footnote).foregroundStyle(.secondary)
                Spacer()
                Button("Estimate") { submit(trimmed) }
                    .buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
                    .disabled(trimmed.isEmpty)
            }
            .padding()
            .screen(.food)
            .navigationTitle("Describe your meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .task { focused = true }
        }
        .presentationDetents([.medium, .large])
    }
}
