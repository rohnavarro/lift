import Core
import SwiftUI

/// The day's food: what is left of the goal, the water and each meal.
struct MealsView: View {
    @Environment(Nutrition.self) private var nutrition
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var addMeal: Meal?
    @State private var showsSettings = false
    @State private var picksDay = false
    @State private var setsGoal = false
    @State private var edited: FoodEntry?
    /// What the screen last reacted to: held while food is added on top of it, so the arc grows in front of the user.
    @State private var shown: (day: String, entries: [FoodEntry])?
    /// One counter per reaction.
    @State private var gains = 0
    @State private var lifts = 0
    @State private var flips = 0
    @State private var pours = 0
    @State private var arrivals: [Meal: Int] = [:]
    @State private var slides = 0
    @State private var slideFrom = 0.0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    NutritionSummary(
                        total: shown.map { total($0.entries) } ?? nutrition.total, goal: nutrition.log.goal?.daily,
                        entries: nutrition.dayEntries, gains: gains, add: { addMeal = $0 }, setGoal: { setsGoal = true })
                    WaterBlock(pours: $pours)
                        .overlay(alignment: .topTrailing) { kilo }
                        // Room for him to stand on the block, clear of the numbers above.
                        .padding(.top, 8)
                    VStack(spacing: 0) {
                        ForEach(Meal.allCases, id: \.self) { meal in
                            if meal != Meal.allCases.first { Divider() }
                            MealSection(meal: meal, arrivals: arrivals[meal, default: 0], add: { addMeal = meal }, edit: { edited = $0 })
                        }
                    }
                }
                .padding(.horizontal).padding(.bottom)
                // The day slides in from the side it is on.
                .keyframeAnimator(initialValue: 0.0, trigger: slides) { content, x in
                    content.offset(x: x).opacity(1 - abs(x) / 90)
                } keyframes: { _ in
                    MoveKeyframe(slideFrom)
                    SpringKeyframe(0, duration: 0.45, spring: .snappy)
                }
            }
            .screen(.food)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { DayPicker(picks: $picksDay).tint(.white) }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showsSettings = true } label: { Label("Meal settings", systemImage: "slider.horizontal.3") }.tint(.white)
                }
            }
            .onChange(of: nutrition.dayEntries, initial: true) { follow() }
            .onChange(of: addMeal) {
                guard addMeal == nil else { return }
                Task {
                    // Once the sheet is out of the way.
                    if !Motion.still(reduceMotion) { try? await Task.sleep(for: .milliseconds(300)) }
                    follow()
                }
            }
            .onChange(of: nutrition.day) { old, new in
                // Two empty days have the same entries, so this is what tells them apart.
                follow()
                guard !Motion.still(reduceMotion) else { return }
                slideFrom = new > old ? 60 : -60
                slides += 1
            }
            .sensoryFeedback(.success, trigger: flips)
            .sheet(isPresented: $setsGoal) { GoalSheet() }
            .sheet(item: $addMeal) { AddFoodView(meal: $0) }
            .sheet(isPresented: $showsSettings) { MealSettings() }
            .sheet(isPresented: $picksDay) { CalendarSheet() }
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

    private func follow() {
        guard addMeal == nil else { return }
        let old = shown
        let entries = nutrition.dayEntries
        withAnimation(Motion.still(reduceMotion) ? nil : .spring(duration: 0.8, bounce: 0.2)) { shown = (nutrition.day, entries) }
        guard let old, old.day == nutrition.day else { return }
        let known = Set(old.entries.map(\.id))
        let new = entries.filter { !known.contains($0.id) }
        guard !new.isEmpty else { return }
        for meal in Set(new.map(\.meal)) { arrivals[meal, default: 0] += 1 }
        gains += 1
        if let goal = nutrition.log.goal?.daily.protein, total(old.entries).protein < goal, total(entries).protein >= goal {
            flips += 1
        } else {
            lifts += 1
        }
    }

    private func total(_ entries: [FoodEntry]) -> Nutrients { entries.reduce(.zero) { $0 + $1.nutrients } }

    private var kilo: some View {
        let protein = nutrition.log.goal.map { nutrition.total.protein >= $0.daily.protein } ?? false
        let waits = nutrition.isToday && nutrition.dayEntries.isEmpty && Calendar.current.component(.hour, from: .now) >= 9
        return Mascot(mood: protein ? .happy : waits ? .waiting : .normal)
            .frame(height: 22)
            .kiloMove(.lift, on: lifts)
            .kiloMove(.nod, on: pours)
            .kiloMove(.flip, on: flips)
            .onTapGesture { lifts += 1 }
            .offset(y: -22)
            .padding(.trailing, 22)
    }
}

/// Still under Reduce Motion and in UI tests, like the mascot.
enum Motion {
    static func still(_ reduceMotion: Bool) -> Bool { reduceMotion || Moving.isFrozen }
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
                .listRowBackground(Color.card)
            }
            .scrollContentBackground(.hidden)
            .screen(.food)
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
    @Binding var picks: Bool
    @Environment(Nutrition.self) private var nutrition

    var body: some View {
        HStack(spacing: 0) {
            arrow("Previous day", "chevron.left", by: -1)
            Button { picks = true } label: {
                title.font(.headline).lineLimit(1).minimumScaleFactor(0.8).frame(minWidth: 110, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("meals-day")
            arrow("Next day", "chevron.right", by: 1).disabled(nutrition.isToday)
        }
    }

    private var title: Text {
        if nutrition.isToday { return Text("Today") }
        if nutrition.day == Days.adding(-1, to: nutrition.today) { return Text("Yesterday") }
        let date = Days.noon(nutrition.day).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        return Text(verbatim: date.prefix(1).uppercased() + date.dropFirst())
    }

    private func arrow(_ label: LocalizedStringKey, _ systemImage: String, by days: Int) -> some View {
        Button { nutrition.day = Days.adding(days, to: nutrition.day) } label: {
            Image(systemName: systemImage).font(.subheadline.weight(.bold)).frame(width: 40, height: 44)
        }
        .accessibilityLabel(label)
    }
}

private struct CalendarSheet: View {
    @Environment(Nutrition.self) private var nutrition
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            DatePicker("Day", selection: day, in: ...Nutrition.date(of: nutrition.today, hour: 23, minute: 59), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .padding(.horizontal)
                .frame(maxHeight: .infinity, alignment: .top)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private var day: Binding<Date> {
        Binding { Nutrition.date(of: nutrition.day) } set: { nutrition.day = Days.key($0) }
    }
}

/// What is left of the goal as an arc; past it, says by how much. Without a goal, what was eaten.
/// Tapping a macro shows the foods that gave the most of it. A day with nothing in it asks for the first meal.
private struct NutritionSummary: View {
    let total: Nutrients
    let goal: Nutrients?
    let entries: [FoodEntry]
    /// Changes when food was just logged: a light runs along the new stretch of the arc.
    let gains: Int
    let add: (Meal) -> Void
    let setGoal: () -> Void
    @Environment(Nutrition.self) private var nutrition
    @State private var opened: KeyPath<Nutrients, Double>?
    @State private var isIn = false
    /// Where the arc was before it last grew.
    @State private var grewFrom = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let sources = opened.map(top) ?? []
        VStack(alignment: .leading, spacing: 8) {
            calories.frame(maxWidth: .infinity)
            if entries.isEmpty {
                empty
            } else {
                HStack(alignment: .top, spacing: 0) {
                    macro("Protein", \.protein, goal?.protein, .food, order: 0).accessibilityIdentifier("macro-protein")
                    macro("Carbs", \.carbs, goal?.carbs, Color(hex: 0xFFC94D), order: 1)
                    macro("Fat", \.fat, goal?.fat, .body, order: 2)
                }
                // The cells' own padding, so their text lines up with the screen's.
                .padding(.horizontal, -8)
            }
            if let most = sources.first?.grams {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Where it came from").font(.footnote).foregroundStyle(.secondary)
                    ForEach(sources, id: \.id) { source in
                        HStack(spacing: 8) {
                            Text(verbatim: source.name).lineLimit(1).frame(width: 140, alignment: .leading)
                            Bar(share: source.grams / most, color: .food)
                            Text(verbatim: "\(whole(source.grams)) g").font(.figure(.footnote)).frame(width: 48, alignment: .trailing)
                        }
                        .font(.footnote)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .animation(Motion.still(reduceMotion) ? nil : .snappy, value: opened)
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
        let closed = isClosed
        let share = goal.map { $0.kcal > 0 ? min(max(total.kcal / $0.kcal, 0), 1) : 0 } ?? 0
        // From nothing eaten when the screen opens, so the arc draws itself and the number counts.
        let drawn = isIn ? share : 0
        let number = closed || goal == nil ? (isIn ? total.kcal : 0) : abs((goal?.kcal ?? 0) - (isIn ? total.kcal : 0))
        let target = whole(goal?.kcal ?? 0)
        return ZStack {
            arc(1, .white.opacity(0.12))
            arc(drawn, over ? Subject.food.fill : .food).opacity(drawn > 0 ? 1 : 0)
            // Along the whole arc when the goal is met.
            Color.clear.keyframeAnimator(initialValue: 1.0, trigger: Motion.still(reduceMotion) ? 0 : gains) { _, run in
                Glint(from: closed ? 0 : grewFrom, to: share, run: run)
                    .stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .padding(11)
            } keyframes: { _ in
                MoveKeyframe(0)
                CubicKeyframe(1, duration: 0.9)
            }
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    (goal == nil ? (entries.isEmpty ? Text("Daily intake") : Text("Eaten")) : over ? Text("Over the goal") : closed ? Text("On target") : Text("Left to eat"))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(closed ? Color.food : .white.opacity(0.7))
                    if goal == nil, entries.isEmpty {
                        Text("No goal").font(.poster(48))
                    } else {
                        Counting(value: number)
                            .font(.poster(96))
                            .foregroundStyle(closed ? Color.food : .white)
                            .lineLimit(1).minimumScaleFactor(0.6)
                        (goal == nil ? Text(verbatim: "kcal") : Text("of \(target) kcal"))
                            .font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                    }
                }
                .accessibilityElement(children: .combine)
                if goal == nil {
                    Button("Set a goal", action: setGoal).buttonStyle(PillButtonStyle()).padding(.top, 8)
                }
            }
            .padding(.horizontal, 36)
        }
        .frame(width: 264, height: 264)
        // The open quarter at the bottom is not worth the room.
        .padding(.bottom, -32)
        .entering($isIn)
        .onChange(of: share) { old, _ in grewFrom = old }
        .sensoryFeedback(.success, trigger: closed) { _, now in now }
    }

    /// Within the goal and as good as there.
    private var isClosed: Bool {
        guard let kcal = goal?.kcal, kcal > 0 else { return false }
        return total.kcal >= 0.95 * kcal && total.kcal <= kcal + 0.5
    }

    /// Nothing logged: what Kilo asks at this hour, and the way to answer.
    private var empty: some View {
        let hour = Calendar.current.component(.hour, from: .now)
        let meal: Meal = !nutrition.isToday ? .lunch : hour < 11 ? .breakfast : hour < 15 ? .lunch : hour < 18 ? .snack : .dinner
        let line: LocalizedStringKey = if !nutrition.isToday {
            "Nothing logged on this day."
        } else {
            switch meal {
            case .breakfast: "Nothing yet. Had breakfast?"
            case .lunch: "Nothing yet. Had lunch?"
            case .snack: "Nothing yet. Not even a snack?"
            case .dinner: "Nothing yet. And dinner?"
            }
        }
        let action: LocalizedStringKey = switch meal {
        case .breakfast: "Log breakfast"
        case .lunch: "Log lunch"
        case .snack: "Log a snack"
        case .dinner: "Log dinner"
        }
        return VStack(spacing: 10) {
            Text(line).font(.kilo(.title3))
            Button(action) { add(meal) }.buttonStyle(PillButtonStyle(isPrimary: true))
        }
        .frame(maxWidth: .infinity)
    }

    private func arc(_ share: Double, _ color: Color) -> some View {
        Circle().trim(from: 0, to: 0.75 * share)
            .stroke(color, style: StrokeStyle(lineWidth: 22, lineCap: .round))
            .rotationEffect(.degrees(135))
            .padding(11)
    }

    private func macro(_ title: LocalizedStringKey, _ part: KeyPath<Nutrients, Double>, _ goal: Double?, _ color: Color, order: Int) -> some View {
        let eaten = total[keyPath: part]
        let excess = goal.map { eaten - $0 } ?? 0
        let over = excess > 0.5
        let amount = "\(whole(excess)) g"
        // Protein, the one that matters most, speaks up while still far in the evening.
        let isFar = part == \Nutrients.protein && nutrition.isToday && Calendar.current.component(.hour, from: .now) >= 18
            && eaten < 0.7 * (goal ?? 0)
        let missing = whole(max(0, -excess))
        let cell = VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(verbatim: whole(eaten)).font(.poster(34)).contentTransition(.numericText())
                Text(verbatim: goal.map { "/\(whole($0))" } ?? "g").font(.footnote).foregroundStyle(.secondary)
            }
            Text(title).font(.footnote).foregroundStyle(isFar ? Color.food : .secondary)
            if let goal { Bar(share: goal > 0 ? eaten / goal : 0, color: color, height: isFar ? 8 : 5, delay: 0.15 + 0.15 * Double(order)) }
            if over { Text("\(amount) over").font(.caption2).foregroundStyle(.secondary) }
            if isFar { Text("\(missing) g to go").font(.caption2.weight(.semibold)).foregroundStyle(Color.food) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(opened == part && !entries.isEmpty ? Color.white.opacity(0.08) : .clear, in: .rect(cornerRadius: 14))
        .contentShape(.rect)
        return Button {
            guard !entries.isEmpty else { return }
            opened = opened == part ? nil : part
        } label: { cell }
            .buttonStyle(.plain)
    }

    private func whole(_ value: Double) -> String { Int(value.rounded()).formatted() }
}

private struct Bar: View {
    let share: Double
    let color: Color
    var height = 5.0
    var delay = 0.0
    @State private var isIn = false

    var body: some View {
        Capsule().fill(.white.opacity(0.14))
            .overlay(alignment: .leading) {
                GeometryReader { box in Capsule().fill(color).frame(width: isIn ? box.size.width * min(max(share, 0), 1) : 0) }
            }
            .frame(height: height)
            .entering($isIn, delay: delay)
    }
}

/// A whole number that counts through the values in between while it changes.
private struct Counting: View, Animatable {
    var value: Double
    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View { Text(verbatim: Int(value.rounded()).formatted()) }
}

/// A short light on its way from one share of the arc to another; `run` goes 0 to 1, and at 1 it is gone.
private struct Glint: Shape {
    let from: Double
    let to: Double
    let run: Double

    func path(in rect: CGRect) -> Path {
        let length = 0.12
        let head = from + (to - from + length) * run
        let start = max(from, head - length), end = min(to, head)
        guard run < 1, end > start else { return Path() }
        return Circle().path(in: rect).trimmedPath(from: 0.75 * start, to: 0.75 * end)
    }
}

/// Water of the day on screen: a drop for each bottle of the goal, one tap each, and the block fills with them.
/// A long press goes past the goal.
private struct WaterBlock: View {
    /// Goes up with each bottle drunk here.
    @Binding var pours: Int
    @Environment(Nutrition.self) private var nutrition
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var taps = 0

    var body: some View {
        let count = nutrition.bottles
        let drunk = liters(count), goal = liters(WaterBottle.dailyGoal)
        let full = min(1, Double(count) / Double(WaterBottle.dailyGoal))
        HStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if count == 0 {
                    Text("Water").font(.poster(34))
                    Text("Goal \(goal) L").font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
                } else {
                    Text(verbatim: "\(drunk) L").font(.poster(34)).contentTransition(.numericText())
                    Text("of \(goal) L of water").font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            ForEach(0..<WaterBottle.dailyGoal, id: \.self) { index in
                let filled = index < count
                Button {
                    taps += 1
                    filled ? nutrition.removeBottle() : pour()
                } label: {
                    Image(systemName: filled ? "drop.fill" : "drop")
                        .font(.title)
                        .foregroundStyle(filled ? .white : .white.opacity(0.5))
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                        .overlay { drop(isLast: index == count - 1) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(filled ? Text("Remove a bottle") : Text("Add a bottle"))
            }
        }
        .foregroundStyle(.white)
        .padding(.leading, 18).padding(.trailing, 10).padding(.vertical, 14)
        .background { Liquid(level: full, color: Subject.sleep.fill) }
        .background(Subject.sleep.deep)
        .clipShape(.rect(cornerRadius: 24))
        .animation(Motion.still(reduceMotion) ? nil : .spring(duration: 0.6, bounce: 0.3), value: count)
        .sensoryFeedback(.impact(weight: .medium, intensity: 1), trigger: taps)
        .contentShape(.contextMenuPreview, .rect(cornerRadius: 24))
        .contextMenu {
            Button("Add a bottle", systemImage: "plus") { pour() }
            if count > 0 {
                Button("Remove a bottle", systemImage: "minus") { nutrition.removeBottle() }
            }
        }
    }

    private func pour() {
        nutrition.addBottle()
        pours += 1
    }

    /// Falls from the bottle just drunk into the water.
    private func drop(isLast: Bool) -> some View {
        Color.clear.keyframeAnimator(initialValue: 1.0, trigger: Motion.still(reduceMotion) ? 0 : pours) { _, fall in
            Image(systemName: "drop.fill").font(.footnote)
                .offset(y: 8 + 24 * fall)
                .opacity(isLast && fall < 1 ? 1 - fall * fall : 0)
        } keyframes: { _ in
            MoveKeyframe(0)
            CubicKeyframe(1, duration: 0.5)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func liters(_ bottles: Int) -> String { (Double(bottles) * WaterBottle.liters).formatted() }
}

/// A meal in one line; a tap opens what was eaten, to edit or remove.
private struct MealSection: View {
    let meal: Meal
    /// Goes up when food arrives in this meal: the line lights up once.
    let arrivals: Int
    let add: () -> Void
    let edit: (FoodEntry) -> Void
    @Environment(Nutrition.self) private var nutrition
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isOpen = false

    var body: some View {
        let entries = nutrition.entries(meal)
        let kcal = entries.reduce(0) { $0 + $1.nutrients.kcal }
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button { withAnimation(Motion.still(reduceMotion) ? nil : .snappy) { isOpen.toggle() } } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(meal.title).font(.headline)
                            Spacer(minLength: 0)
                            if !entries.isEmpty { Text(verbatim: Int(kcal.rounded()).formatted()).font(.figure(.title3)).contentTransition(.numericText()) }
                        }
                        if !entries.isEmpty, !isOpen {
                            Text(verbatim: entries.map(\.food.name).joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .padding(.vertical, 8)
                    .frame(minHeight: 60)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    if !nutrition.isToday, !entries.isEmpty {
                        Button("Copy to today", systemImage: "arrow.uturn.forward") {
                            nutrition.copyToToday(meal, from: nutrition.day)
                            nutrition.day = nutrition.today
                        }
                    }
                }
                Button(action: add) {
                    Image(systemName: "plus").font(.title3.weight(.semibold)).foregroundStyle(Color.food).frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("Add food to \(Text(meal.title))"))
            }
            if isOpen {
                ForEach(entries) { entry in
                    SwipeToRemove(label: Text("Remove \(entry.food.name)")) {
                        withAnimation(Motion.still(reduceMotion) ? nil : .snappy) { nutrition.remove([entry.id]) }
                    } row: {
                        Button { edit(entry) } label: { EntryRow(entry: entry) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Log again today", systemImage: "arrow.counterclockwise") { nutrition.logAgain(entry) }
                            }
                    }
                    .transition(.opacity)
                }
            }
        }
        // Rows come out from under the line.
        .clipped()
        .background {
            Color.clear.keyframeAnimator(initialValue: 0.0, trigger: Motion.still(reduceMotion) ? 0 : arrivals) { _, glow in
                RoundedRectangle(cornerRadius: 14).fill(Color.food.opacity(0.22 * glow)).padding(.horizontal, -8)
            } keyframes: { _ in
                CubicKeyframe(1, duration: 0.15)
                CubicKeyframe(0, duration: 0.8)
            }
        }
    }
}

private struct EntryRow: View {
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
        .padding(.vertical, 8)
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
                .listRowBackground(Color.card)
            }
            .scrollContentBackground(.hidden)
            .screen(.food)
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
