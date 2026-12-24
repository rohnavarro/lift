import Core
import SwiftUI

/// The weekdays the commitment plans the gym on. A change counts from the next Monday, since the goal is weekly.
struct TrainingDaysSettings: View {
    /// What the switches show: the saved days, or what is being chosen.
    @State private var days: Set<Int> = []
    /// What is saved and counts or will count: the pending days if there are any.
    @State private var saved: Set<Int> = []
    @State private var pendingFrom: String?

    var body: some View {
        let calendar = Calendar.current
        Form {
            Group {
            Section {
                VStack(alignment: .leading, spacing: 0) {
                    Text(days.count, format: .number).font(.poster(110)).contentTransition(.numericText())
                    Text("Weekly goal").font(.headline).foregroundStyle(.secondary)
                }
                .animation(.spring, value: days.count)
                .accessibilityElement(children: .combine)
                .listRowBackground(Color.clear)
            }
            Section {
                ForEach(1...7, id: \.self) { day in
                    // Numbered from Monday, 1, to Sunday, 7; the symbols start on Sunday.
                    Toggle(isOn: Binding(
                        get: { days.contains(day) },
                        set: { if $0 { days.insert(day) } else { days.remove(day) } })
                    ) {
                        Text(verbatim: calendar.standaloneWeekdaySymbols[day % 7])
                    }
                    // At least one day stays.
                    .disabled(days == [day])
                }
            } footer: {
                Text("The weekly goal is the number of training days. A change counts from the next Monday, because the goal is weekly; the weeks gone by keep the days they had. At least one day stays.")
            }
            Section {
                MainButton("Save") {
                    CommitmentStore.shared.setTrainingDays(days)
                    refresh()
                }
                .disabled(days == saved)
                if let pendingFrom {
                    LabeledContent {
                        Text(Days.noon(pendingFrom), format: .dateTime.day().month(.abbreviated))
                    } label: {
                        Text("Counts from Monday").foregroundStyle(.secondary)
                    }
                    Button("Cancel change") {
                        CommitmentStore.shared.setTrainingDays(CommitmentStore.shared.rules.trainingDays(on: Days.key(.now)))
                        refresh()
                    }
                }
            }
            }
            .settingsRows()
        }
        .settingsSurface()
        .navigationTitle("Training days")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: refresh)
    }

    private func refresh() {
        let rules = CommitmentStore.shared.rules, today = Days.key(.now)
        let pending = rules.pendingTrainingDays(today: today)
        pendingFrom = pending?.from
        saved = pending?.days ?? rules.trainingDays(on: today)
        days = saved
    }
}

/// The days that neither count nor fail. A new one starts tomorrow at the earliest; a coming one can be changed or removed;
/// a running one only has its end moved, to today or later; past ones stay as they were (`CommitmentRules.allowsVacations`).
struct VacationsSettings: View {
    private struct Editing: Identifiable {
        let id = UUID()
        let original: ClosedRange<String>?
    }

    @State private var list: [ClosedRange<String>] = []
    @State private var today = Days.key(.now)
    @State private var pending = false
    @State private var editing: Editing?

    var body: some View {
        Form {
            Group {
            Section {
                if list.isEmpty { Text("No vacations").foregroundStyle(.secondary) }
                ForEach(list, id: \.self) { row($0) }
                MainButton("Add vacation") { editing = Editing(original: nil) }
            } footer: {
                Text("A new vacation starts tomorrow at the earliest. A coming one can be changed or removed. One running can only have its end moved, to today or later. Past ones stay as they were.")
            }
            if pending {
                Section {
                    LabeledContent {
                        Button("Cancel change") {
                            let rules = CommitmentStore.shared.rules
                            CommitmentStore.shared.setVacations(rules.vacations(on: today))
                            refresh()
                        }
                        .buttonStyle(.borderless)
                    } label: {
                        Text("Counts from tomorrow").foregroundStyle(.secondary)
                    }
                }
            }
            }
            .settingsRows()
        }
        .settingsSurface()
        .navigationTitle("Vacations")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: refresh)
        .sheet(item: $editing) { item in
            VacationEditor(original: item.original, today: today) { new in
                let saved = CommitmentStore.shared.setVacations(list.filter { $0 != item.original } + (new.map { [$0] } ?? []))
                refresh()
                return saved
            }
        }
    }

    @ViewBuilder private func row(_ range: ClosedRange<String>) -> some View {
        let over = range.upperBound < today
        let state: LocalizedStringKey = over ? "Over" : range.lowerBound <= today ? "Running" : "Coming up"
        let content = HStack {
            Text(verbatim: Self.describe(range))
            Spacer()
            Text(state).foregroundStyle(.secondary)
        }
        if over {
            content.foregroundStyle(.secondary)
        } else {
            Button { editing = Editing(original: range) } label: { content }.foregroundStyle(.primary)
        }
    }

    static func describe(_ range: ClosedRange<String>) -> String {
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        return [range.lowerBound, range.upperBound].map { Days.noon($0).formatted(style) }.joined(separator: " – ")
    }

    private func refresh() {
        let rules = CommitmentStore.shared.rules
        today = Days.key(.now)
        list = rules.vacations(on: Days.adding(1, to: today)).sorted { $0.lowerBound < $1.lowerBound }
        pending = rules.pendingVacations(today: today) != nil
    }
}

/// One vacation: its two days, limited to what the rules allow.
private struct VacationEditor: View {
    let original: ClosedRange<String>?
    let today: String
    /// nil removes the vacation. false when the rules refuse the change.
    let save: (ClosedRange<String>?) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var first: Date
    @State private var last: Date
    @State private var refused = false

    init(original: ClosedRange<String>?, today: String, save: @escaping (ClosedRange<String>?) -> Bool) {
        self.original = original
        self.today = today
        self.save = save
        let tomorrow = Days.adding(1, to: today)
        _first = State(initialValue: Days.noon(original?.lowerBound ?? tomorrow))
        _last = State(initialValue: Days.noon(original?.upperBound ?? tomorrow))
    }

    private var isRunning: Bool { original.map { $0.lowerBound <= today } ?? false }

    var body: some View {
        let earliest = Days.noon(isRunning ? today : Days.adding(1, to: today))
        NavigationStack {
            Form {
                Group {
                Section {
                    DatePicker("First day", selection: $first, in: min(first, earliest)..., displayedComponents: .date)
                        .disabled(isRunning)
                    DatePicker("Last day", selection: $last, in: max(first, earliest)..., displayedComponents: .date)
                    if refused { Text("Today and the days gone by can't change.").foregroundStyle(Color.partial) }
                } footer: {
                    if isRunning { Text("This vacation is running: only its last day can move, to today or later.") }
                }
                if original != nil && !isRunning {
                    Section {
                        Button("Remove vacation", role: .destructive) { finish(nil) }
                    }
                }
                }
                .settingsRows()
            }
            .settingsSurface()
            .navigationTitle("Vacation")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: first) { if last < first { last = first } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { finish(Days.key(first)...Days.key(last)) }
                }
            }
        }
    }

    private func finish(_ range: ClosedRange<String>?) {
        if save(range) { dismiss() } else { refused = true }
    }
}
