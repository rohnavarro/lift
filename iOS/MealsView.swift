import Core
import SwiftUI

/// The day's food: what is left of the goal, and each meal.
struct MealsView: View {
    @Environment(Nutrition.self) private var nutrition
    @State private var addsFood = false
    @State private var addMeal: Meal?
    @State private var setsGoal = false
    @State private var edited: FoodEntry?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    KiloWordCard()
                    BodyCard()
                    DayStrip()
                    if let goal = nutrition.log.goal {
                        GoalRings(total: nutrition.total, goal: goal.daily)
                    } else {
                        goalInvite
                    }
                    WaterRow()
                    ForEach(Meal.allCases, id: \.self) { meal in
                        MealCard(meal: meal, add: { add(meal) }, edit: { edited = $0 })
                    }
                }
                .padding()
                // Room for the add button.
                .padding(.bottom, 72)
            }
            .screen()
            .navigationTitle("Meals")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if nutrition.log.goal != nil {
                    Button { setsGoal = true } label: { Label("Daily goal", systemImage: "target") }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                Button { add(nil) } label: {
                    Image(systemName: "plus").font(.title2.bold()).foregroundStyle(Color.onDone)
                        .frame(width: 60, height: 60).background(Color.done, in: .circle)
                        .shadow(color: .black.opacity(0.4), radius: 8, y: 4)
                }
                .padding(20)
                .accessibilityLabel("Add food")
            }
            .sheet(isPresented: $addsFood) { AddFoodView(meal: addMeal ?? .byTime()) }
            .sheet(isPresented: $setsGoal) { GoalSheet() }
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

    private var goalInvite: some View {
        Button { setsGoal = true } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Set a daily goal").font(.headline)
                    Text("Kilo suggests calories and macros from your weight, height and age.").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .card()
        }
        .buttonStyle(.plain)
    }

    private func add(_ meal: Meal?) {
        addMeal = meal
        addsFood = true
    }
}

/// The week of the day on screen; a dot marks days with food logged.
private struct DayStrip: View {
    @Environment(Nutrition.self) private var nutrition

    var body: some View {
        let week = Days.week(of: nutrition.day)
        HStack(spacing: 0) {
            Button { move(-7) } label: { Image(systemName: "chevron.left").frame(width: 28, height: 44) }
                .accessibilityLabel("Previous week")
            ForEach(week, id: \.self) { day in
                dayButton(day)
            }
            Button { move(7) } label: { Image(systemName: "chevron.right").frame(width: 28, height: 44) }
                .accessibilityLabel("Next week")
                .disabled(week.contains(nutrition.today))
        }
        .font(.subheadline.weight(.semibold))
    }

    private func dayButton(_ day: String) -> some View {
        let date = Nutrition.date(of: day)
        let selected = day == nutrition.day
        let logged = !nutrition.log.entries(on: day).isEmpty
        return Button { nutrition.day = day } label: {
            VStack(spacing: 4) {
                Text(date, format: .dateTime.weekday(.abbreviated)).font(.caption).foregroundStyle(.secondary)
                Text(date, format: .dateTime.day())
                    .font(.number(.body))
                    .foregroundStyle(selected ? Color.onDone : Color.primary)
                    .frame(width: 36, height: 36)
                    .background(selected ? Color.done : Color.clear, in: .circle)
                    .overlay { if day == nutrition.today, !selected { Circle().strokeBorder(Color.plate, lineWidth: 2) } }
                Circle().fill(logged ? Color.done : Color.clear).frame(width: 5, height: 5)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(day > nutrition.today)
        .accessibilityLabel(Text(date, format: .dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func move(_ days: Int) {
        let target = Days.adding(days, to: nutrition.day)
        nutrition.day = min(target, nutrition.today)
    }
}

/// Bottles of water of the day on screen: one tap, one bottle.
private struct WaterRow: View {
    @Environment(Nutrition.self) private var nutrition

    var body: some View {
        let count = nutrition.log.bottles(on: nutrition.day).count
        HStack(spacing: 12) {
            Text("Water: \(count) of \(WaterBottle.dailyGoal) bottles").font(.headline)
            Spacer(minLength: 0)
            Button { nutrition.removeBottle() } label: { Image(systemName: "minus").font(.headline).frame(width: 44, height: 44) }
                .disabled(count == 0)
                .accessibilityLabel("Remove a bottle")
            Button { nutrition.addBottle() } label: {
                Image(systemName: "plus").font(.title3.bold()).foregroundStyle(Color.onDone)
                    .frame(width: 64, height: 44).background(Color.done, in: .capsule)
            }
            .accessibilityLabel("Add a bottle")
        }
        .card()
    }
}

private struct GoalRings: View {
    let total: Nutrients
    let goal: Nutrients
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let columns = typeSize.isAccessibilitySize ? 2 : 4
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4, alignment: .top), count: columns), spacing: 16) {
            Ring(title: "Calories", eaten: total.kcal, goal: goal.kcal, unit: "")
            Ring(title: "Protein", eaten: total.protein, goal: goal.protein, unit: "g")
            Ring(title: "Carbs", eaten: total.carbs, goal: goal.carbs, unit: "g")
            Ring(title: "Fat", eaten: total.fat, goal: goal.fat, unit: "g")
        }
        .card()
    }
}

/// Fills as the day's food reaches the goal; past it, turns orange and says by how much.
private struct Ring: View {
    let title: LocalizedStringKey
    let eaten: Double
    let goal: Double
    let unit: String
    @ScaledMetric(relativeTo: .body) private var size = 62.0
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Two of the largest rings don't fit side by side; normal sizes stay under the cap.
        let side = min(size, 140)
        let lines: Int? = typeSize.isAccessibilitySize ? nil : 1
        let left = goal - eaten
        let over = left < -0.5
        let share = goal > 0 ? min(eaten / goal, 1) : 0
        let amount = unit.isEmpty ? String(Int(abs(left).rounded())) : "\(Int(abs(left).rounded())) \(unit)"
        let target = unit.isEmpty ? String(Int(goal.rounded())) : "\(Int(goal.rounded())) \(unit)"
        VStack(spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(lines).minimumScaleFactor(0.7)
            ZStack {
                Circle().stroke(Color.raised, lineWidth: 6)
                Circle().trim(from: 0, to: share)
                    .stroke(over ? Color.partial : Color.done, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(verbatim: String(Int(eaten.rounded())))
                    .font(.number(.subheadline)).lineLimit(1).minimumScaleFactor(0.5).padding(8)
                    .contentTransition(.numericText())
            }
            .frame(width: side, height: side)
            .animation(.snappy, value: eaten)
            (over ? Text("\(amount) over") : Text("\(amount) left"))
                .font(.caption2).foregroundStyle(over ? Color.partial : Color.secondary)
                .lineLimit(lines).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(over ? Text("\(amount) over the goal") : Text("\(amount) left of \(target)"))
    }
}

private struct MealCard: View {
    let meal: Meal
    let add: () -> Void
    let edit: (FoodEntry) -> Void
    @Environment(Nutrition.self) private var nutrition

    var body: some View {
        let entries = nutrition.entries(meal)
        let kcal = entries.reduce(0) { $0 + $1.nutrients.kcal }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(meal.title).font(.headline)
                    if !entries.isEmpty { Text(verbatim: "\(Int(kcal.rounded())) kcal").font(.subheadline).foregroundStyle(.secondary) }
                }
                .accessibilityElement(children: .combine)
                Spacer()
                Menu {
                    Button("Add food", systemImage: "plus", action: add)
                    if !nutrition.isToday, !entries.isEmpty {
                        Button("Copy to today", systemImage: "arrow.uturn.forward") {
                            nutrition.copyToToday(meal, from: nutrition.day)
                            nutrition.day = nutrition.today
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.headline).frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("\(Text(meal.title)) options"))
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
            if entries.isEmpty {
                Button(action: add) { Label("Add food", systemImage: "plus").font(.subheadline.weight(.semibold)) }
                    .frame(minHeight: 44)
            }
        }
        .card()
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
