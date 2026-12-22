import Core
import SwiftUI

/// The day's food: what is left of the goal, the water and each meal.
struct MealsView: View {
    @Environment(Nutrition.self) private var nutrition
    @State private var addMeal: Meal?
    @State private var showsSettings = false
    @State private var edited: FoodEntry?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    DayPicker()
                    NutritionCard(total: nutrition.total, goal: nutrition.log.goal?.daily, entries: nutrition.log.entries(on: nutrition.day))
                    WaterRow()
                    VStack(spacing: 8) {
                        ForEach(Meal.allCases, id: \.self) { meal in
                            if meal != Meal.allCases.first { Divider() }
                            MealSection(meal: meal, add: { addMeal = meal }, edit: { edited = $0 })
                        }
                    }
                    .card()
                }
                .padding()
            }
            .screen()
            .navigationTitle("Meals")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button { showsSettings = true } label: { Label("Meal settings", systemImage: "slider.horizontal.3") }
            }
            .sheet(item: $addMeal) { AddFoodView(meal: $0) }
            .sheet(isPresented: $showsSettings) { MealSettings() }
            .sheet(item: $edited) { entry in
                NavigationStack {
                    AmountEditor(food: entry.food, grams: entry.grams, portion: entry.portion, action: "Save") { grams, portion in
                        var changed = entry
                        changed.grams = grams
                        changed.portion = portion
                        nutrition.update(changed)
                    }
                }
                .presentationDetents([.medium, .large])
            }
        }
    }
}

/// The daily goal and the body, which are set up rather than looked at every day.
private struct MealSettings: View {
    @Environment(Nutrition.self) private var nutrition
    @Environment(BathroomScale.self) private var scale
    @Environment(\.dismiss) private var dismiss
    @State private var setsGoal = false
    @State private var opensBody = false
    @State private var detent = PresentationDetent.medium

    var body: some View {
        NavigationStack {
            Form {
                Group {
                row("Daily goal") {
                    if let goal = nutrition.log.goal {
                        Text(verbatim: "\(Int(goal.daily.kcal.rounded()).formatted()) kcal")
                    } else {
                        Text("Not set")
                    }
                } action: {
                    setsGoal = true
                }
                row("Body and scale") {
                    if let last = scale.weighings.last {
                        Text(last.weightKg.kilograms)
                    } else if !scale.isOn {
                        Text("Connect scale")
                    }
                } action: {
                    if scale.weighings.isEmpty { scale.setEnabled(true) }
                    detent = .large
                    opensBody = true
                }
                }
                .listRowBackground(Color.slate)
            }
            .scrollContentBackground(.hidden)
            .screen()
            .navigationTitle("Meal settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .navigationDestination(isPresented: $opensBody) { BodyView() }
            .sheet(isPresented: $setsGoal) { GoalSheet() }
        }
        .presentationDetents([.medium, .large], selection: $detent)
    }

    private func row(_ title: LocalizedStringKey, @ViewBuilder state: () -> some View, action: @escaping () -> Void) -> some View {
        let value = state()
        return Button(action: action) {
            HStack(spacing: 8) {
                Text(title).foregroundStyle(Color.primary)
                Spacer(minLength: 0)
                value.foregroundStyle(Color.secondary)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Color.secondary)
            }
        }
    }
}

/// The day on screen, one step at a time or picked from a calendar.
private struct DayPicker: View {
    @Environment(Nutrition.self) private var nutrition
    @State private var picks = false

    var body: some View {
        HStack(spacing: 8) {
            arrow("Previous day", "chevron.left", by: -1)
            Button { picks = true } label: {
                title.font(.headline).frame(minWidth: 160, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("meals-day")
            arrow("Next day", "chevron.right", by: 1).disabled(nutrition.isToday)
        }
        .frame(maxWidth: .infinity)
        .sheet(isPresented: $picks) {
            NavigationStack {
                DatePicker("Day", selection: day, in: ...Nutrition.date(of: nutrition.today, hour: 23, minute: 59), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .padding(.horizontal)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { picks = false } } }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var day: Binding<Date> {
        Binding { Nutrition.date(of: nutrition.day) } set: { nutrition.day = Days.key($0) }
    }

    private var title: Text {
        if nutrition.isToday { return Text("Today") }
        if nutrition.day == Days.adding(-1, to: nutrition.today) { return Text("Yesterday") }
        let date = Nutrition.date(of: nutrition.day).formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
        return Text(verbatim: date.prefix(1).uppercased() + date.dropFirst())
    }

    private func arrow(_ label: LocalizedStringKey, _ systemImage: String, by days: Int) -> some View {
        Button { nutrition.day = Days.adding(days, to: nutrition.day) } label: {
            Image(systemName: systemImage).font(.headline).frame(width: 44, height: 44)
        }
        .accessibilityLabel(label)
    }
}

/// What is left of the goal; past it, turns orange and says by how much. Without a goal, what was eaten.
/// Tapping a macro shows the foods that gave the most of it.
private struct NutritionCard: View {
    let total: Nutrients
    let goal: Nutrients?
    let entries: [FoodEntry]
    @State private var opened: KeyPath<Nutrients, Double>?

    var body: some View {
        let sources = opened.map(top) ?? []
        VStack(alignment: .leading, spacing: 14) {
            calories
            HStack(alignment: .top, spacing: 0) {
                macro("Protein", \.protein, goal?.protein).accessibilityIdentifier("macro-protein")
                macro("Carbs", \.carbs, goal?.carbs)
                macro("Fat", \.fat, goal?.fat)
            }
            // The cells' own padding, so their text lines up with the calories.
            .padding(.horizontal, -8)
            if let most = sources.first?.grams {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Where it came from").font(.caption).foregroundStyle(.secondary)
                    ForEach(sources, id: \.id) { source in
                        HStack(spacing: 8) {
                            Text(verbatim: source.name).lineLimit(1).frame(width: 140, alignment: .leading)
                            bar(source.grams, most, over: false)
                            Text(verbatim: "\(whole(source.grams)) g").font(.figure(.footnote)).frame(width: 48, alignment: .trailing)
                        }
                        .font(.footnote)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .card()
        .animation(.snappy, value: total.kcal)
        .animation(.snappy, value: opened)
        .sensoryFeedback(.selection, trigger: opened)
    }

    /// The three foods that gave the most of `part`, entries of the same food added up.
    private func top(_ part: KeyPath<Nutrients, Double>) -> [(id: String, name: String, grams: Double)] {
        let foods = Dictionary(grouping: entries, by: \.food.id).values.map { same in
            (id: same[0].food.id, name: same[0].food.name, grams: same.reduce(0) { $0 + $1.nutrients[keyPath: part] })
        }
        return Array(foods.filter { $0.grams >= 0.5 }.sorted { ($1.grams, $0.name) < ($0.grams, $1.name) }.prefix(3))
    }

    private var calories: some View {
        let left = goal.map { $0.kcal - total.kcal }
        let over = (left ?? 0) < -0.5
        let target = whole(goal?.kcal ?? 0)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: whole(left.map(abs) ?? total.kcal))
                    // Font.figure at a size no text style has.
                    .font(.system(size: 46, weight: .light).monospacedDigit())
                    .foregroundStyle(over ? Color.partial : Color.primary)
                    .contentTransition(.numericText())
                Group {
                    if goal == nil {
                        Text("kcal eaten")
                    } else if over {
                        Text("kcal over \(target)")
                    } else {
                        Text("kcal left of \(target)")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(over ? Color.partial : Color.secondary)
            }
            if let goal { bar(total.kcal, goal.kcal, over: over) }
        }
        .accessibilityElement(children: .combine)
    }

    private func macro(_ title: LocalizedStringKey, _ part: KeyPath<Nutrients, Double>, _ goal: Double?) -> some View {
        let eaten = total[keyPath: part]
        let excess = goal.map { eaten - $0 } ?? 0
        let over = excess > 0.5
        let amount = "\(whole(excess)) g"
        let cell = VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(verbatim: goal.map { "\(whole(eaten))/\(whole($0))" } ?? "\(whole(eaten)) g")
                .font(.figure(.title3))
                .foregroundStyle(over ? Color.partial : Color.primary)
            if let goal { bar(eaten, goal, over: over) }
            if over { Text("\(amount) over").font(.caption2).foregroundStyle(Color.partial) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(opened == part && !entries.isEmpty ? Color.raised : Color.clear, in: .rect(cornerRadius: 12))
        .contentShape(.rect)
        return Button {
            guard !entries.isEmpty else { return }
            opened = opened == part ? nil : part
        } label: { cell }
            .buttonStyle(.plain)
    }

    private func bar(_ eaten: Double, _ goal: Double, over: Bool) -> some View {
        ProgressView(value: goal > 0 ? min(max(eaten / goal, 0), 1) : 0).tint(over ? Color.partial : Color.plate)
    }

    private func whole(_ value: Double) -> String { Int(value.rounded()).formatted() }
}

/// Water of the day on screen: a drop for each bottle of the goal, one tap each. A long press goes past the goal.
private struct WaterRow: View {
    @Environment(Nutrition.self) private var nutrition
    @State private var taps = 0

    var body: some View {
        let count = nutrition.log.bottles(on: nutrition.day).count
        let drunk = liters(count), goal = liters(WaterBottle.dailyGoal)
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Water").font(.headline)
                Text("\(drunk) of \(goal) L").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            ForEach(0..<WaterBottle.dailyGoal, id: \.self) { index in
                let filled = index < count
                Button {
                    taps += 1
                    filled ? nutrition.removeBottle() : nutrition.addBottle()
                } label: {
                    Image(systemName: filled ? "drop.fill" : "drop")
                        .font(.title)
                        .foregroundStyle(filled ? Color.done : Color.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(filled ? Text("Remove a bottle") : Text("Add a bottle"))
            }
        }
        .card()
        .sensoryFeedback(.selection, trigger: taps)
        .contentShape(.contextMenuPreview, .rect(cornerRadius: 24))
        .contextMenu {
            Button("Add a bottle", systemImage: "plus") { nutrition.addBottle() }
            if count > 0 {
                Button("Remove a bottle", systemImage: "minus") { nutrition.removeBottle() }
            }
        }
    }

    private func liters(_ bottles: Int) -> String { (Double(bottles) * WaterBottle.liters).formatted() }
}

private struct MealSection: View {
    let meal: Meal
    let add: () -> Void
    let edit: (FoodEntry) -> Void
    @Environment(Nutrition.self) private var nutrition

    var body: some View {
        let entries = nutrition.entries(meal)
        let kcal = entries.reduce(0) { $0 + $1.nutrients.kcal }
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                HStack {
                    Text(meal.title).font(.headline)
                    Spacer(minLength: 0)
                    if !entries.isEmpty { Text(verbatim: "\(Int(kcal.rounded())) kcal").font(.subheadline).foregroundStyle(.secondary) }
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
                .accessibilityElement(children: .combine)
                .contextMenu {
                    if !nutrition.isToday, !entries.isEmpty {
                        Button("Copy to today", systemImage: "arrow.uturn.forward") {
                            nutrition.copyToToday(meal, from: nutrition.day)
                            nutrition.day = nutrition.today
                        }
                    }
                }
                Button(action: add) {
                    Image(systemName: "plus").font(.title3).frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("Add food to \(Text(meal.title))"))
            }
            ForEach(entries) { entry in
                SwipeToRemove(label: Text("Remove \(entry.food.name)")) {
                    withAnimation { nutrition.remove([entry.id]) }
                } row: {
                    Button { edit(entry) } label: { EntryRow(entry: entry) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Log again today", systemImage: "arrow.counterclockwise") { nutrition.logAgain(entry) }
                        }
                }
            }
        }
    }
}

struct EntryRow: View {
    let entry: FoodEntry

    var body: some View {
        let nutrients = entry.nutrients
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.food.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text(verbatim: entry.amount).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: "\(Int(nutrients.kcal.rounded())) kcal").font(.subheadline).monospacedDigit()
                MacroText(nutrients: nutrients).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Weight, height, age and aim in; calories and macros out, each one editable.
struct GoalSheet: View {
    @Environment(Nutrition.self) private var nutrition
    @Environment(\.dismiss) private var dismiss
    @AppStorage("goal.weightKg") private var weight = 75.0
    /// When the last Apple Health sample used as the weight was taken, in seconds since 1970.
    @AppStorage("goal.weightDate") private var weightDate = 0.0
    @AppStorage("goal.heightCm") private var height = 175.0
    @AppStorage("goal.age") private var age = 30.0
    @AppStorage("goal.male") private var male = true
    @AppStorage("goal.deltaKcal") private var delta = 0.0
    /// What the user typed over the suggestion; nil follows the suggestion.
    @State private var custom: Nutrients?

    private var suggested: Nutrients {
        NutritionGoal.suggested(weightKg: weight, heightCm: height, age: Int(age), male: male, deltaKcal: delta).daily
    }

    private var daily: Nutrients { custom ?? suggested }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                Section {
                    row("Weight", unit: "kg", value: $weight)
                    row("Height", unit: "cm", value: $height)
                    row("Age", unit: "", value: $age)
                    Picker("Sex", selection: $male) {
                        Text("Male").tag(true)
                        Text("Female").tag(false)
                    }
                    Picker("Aim", selection: $delta) {
                        Text("Lose").tag(-500.0)
                        Text("Maintain").tag(0.0)
                        Text("Gain").tag(300.0)
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    row("Calories", unit: "kcal", value: part(\.kcal))
                    row("Protein", unit: "g", value: part(\.protein))
                    row("Carbs", unit: "g", value: part(\.carbs))
                    row("Fat", unit: "g", value: part(\.fat))
                    if custom != nil {
                        Button("Use the suggestion") { custom = nil }
                    }
                } header: {
                    Text("Daily goal")
                } footer: {
                    Text("Suggested from the numbers above. Change any of them.")
                }
                }
                .listRowBackground(Color.slate)
            }
            .scrollContentBackground(.hidden)
            .screen()
            .navigationTitle("Daily goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        nutrition.setGoal(NutritionGoal(daily: daily, custom: custom != nil))
                        dismiss()
                    }
                    .disabled(daily.kcal <= 0)
                }
            }
            .task {
                // Before Health changes the weight, which an old goal without the flag is compared with.
                custom = nutrition.log.goal?.typed(over: suggested)
                // Health only replaces the weight with a sample newer than the last one used, so a weight typed here stays until the next weigh-in.
                if let latest = await HealthFood.latestWeight(), weight <= 0 || latest.at.timeIntervalSince1970 > weightDate {
                    weight = (latest.kg * 10).rounded() / 10
                    weightDate = latest.at.timeIntervalSince1970
                }
            }
        }
    }

    private func row(_ title: LocalizedStringKey, unit: String, value: Binding<Double>) -> some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                AmountField(title: title, value: value).multilineTextAlignment(.trailing)
                if !unit.isEmpty { Text(verbatim: unit).foregroundStyle(.secondary) }
            }
        }
    }

    private func part(_ key: WritableKeyPath<Nutrients, Double>) -> Binding<Double> {
        Binding {
            daily[keyPath: key]
        } set: {
            var changed = daily
            changed[keyPath: key] = $0
            custom = changed
        }
    }
}
