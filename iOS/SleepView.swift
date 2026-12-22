import Charts
import Core
import SwiftUI

/// The nights from the Apple Watch: how one went, its stages, the last two weeks and the body, with the details one tap away.
struct SleepView: View {
    @Environment(SleepData.self) private var sleep
    /// The night on screen; nil is the newest.
    @State private var shown: String?

    @State private var showsWake = false
    /// Bumped when the wake settings close: the next alarm publishes nothing.
    @State private var visits = 0

    private var night: Night? { sleep.nights.first { $0.day == shown } ?? sleep.nights.last }

    var body: some View {
        _ = visits
        return NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let night {
                        picker(night)
                        ScoreCard(night: night, score: SleepScore(night, previous: sleep.nights))
                        StagesCard(night: night)
                        TrendCard(nights: sleep.nights, until: night.day)
                        BodyCard(night: night, notes: VitalNote.notes(for: night, previous: sleep.nights))
                        thisNight(night)
                    } else {
                        empty
                    }
                    nextAlarm
                }
                .padding()
            }
            .screen()
            .navigationTitle("Sleep")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button { showsWake = true } label: { Label("Wake up", systemImage: "alarm") }
            }
            .sheet(isPresented: $showsWake, onDismiss: { visits += 1 }) { SettingsView(page: .wake) }
            .refreshable { await sleep.load() }
            .task { await sleep.load() }
        }
    }

    private func thisNight(_ night: Night) -> some View {
        NavigationLink {
            Detail(title: "This night") {
                ScoreParts(score: SleepScore(night, previous: sleep.nights))
                Interruptions(night: night)
                let record = sleep.mornings.last { $0.day == night.day }
                let up = WakeAlarm.gotUp[night.day]
                if record != nil || up != nil { MorningCard(record: record, up: up) }
            }
        } label: {
            HStack {
                Text("This night").font(.headline)
                Spacer()
                Chevron()
            }
            .frame(minHeight: 24)
            .card()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var nextAlarm: some View {
        if let next = WakeAlarm.nextAlarm {
            let bed = next.addingTimeInterval(-Sleep.target - Wake.fallingAsleep)
            VStack(spacing: 4) {
                Text("Next alarm \(next.formatted(.dateTime.weekday().hour().minute())) · in bed by \(bed.formatted(date: .omitted, time: .shortened))")
                    .foregroundStyle(.secondary)
                if WakeAlarm.watchArmedFor != next {
                    Text("Open Kilo on the watch tonight so it can wake you.").foregroundStyle(Color.partial)
                }
            }
            .font(.footnote)
            .multilineTextAlignment(.center)
        }
    }

    private func picker(_ night: Night) -> some View {
        let days = sleep.nights.map(\.day)
        let index = days.firstIndex(of: night.day) ?? days.count - 1
        return HStack {
            Button { shown = days[index - 1] } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                .disabled(index == 0)
                .accessibilityLabel("Previous night")
            Spacer()
            VStack(spacing: 2) {
                Text(night.wake, format: .dateTime.weekday(.wide).day().month()).font(.headline)
                Text(verbatim: "\(night.bedtime.formatted(date: .omitted, time: .shortened)) → \(night.wake.formatted(date: .omitted, time: .shortened))")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Button { shown = days[index + 1] } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                .disabled(index == days.count - 1)
                .accessibilityLabel("Next night")
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "bed.double.fill").font(.largeTitle).foregroundStyle(Color.sky)
            Text("Sleep with your Apple Watch").font(.title3.bold())
            Text("Kilo reads your nights from Apple Health: the stages, your heart and your breathing. Turn on Sleep in the Health app and wear the watch to bed.")
                .foregroundStyle(.secondary)
            if sleep.isLoading {
                ProgressView()
            } else {
                Button("Allow Apple Health") { Task { await sleep.load() } }.buttonStyle(PillButtonStyle(isPrimary: true))
            }
        }
        .card()
    }
}

/// "7 h 35 min", in the user's language.
func sleepDuration(_ seconds: TimeInterval) -> String {
    Duration.seconds((seconds / 60).rounded() * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
}

extension SleepStage {
    var color: Color {
        switch self {
        case .awake: .plate
        case .rem: Color(hex: 0x4FC3F7)
        case .core, .asleep: .done
        case .deep: Color(hex: 0x4B2FB8)
        case .inBed: .raised
        }
    }

    var name: String {
        switch self {
        case .awake: String(localized: "Awake")
        case .rem: String(localized: "REM")
        case .core: String(localized: "Core")
        case .deep: String(localized: "Deep")
        case .asleep: String(localized: "Asleep")
        case .inBed: String(localized: "In bed")
        }
    }
}

/// One screen behind a tap.
private struct Detail<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 16) { content }.padding()
        }
        .screen()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct Chevron: View {
    var body: some View { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary) }
}

private struct ScoreCard: View {
    let night: Night
    let score: SleepScore

    var body: some View {
        HStack(spacing: 18) {
            ZStack {
                Circle().stroke(Color.raised, lineWidth: 9)
                Circle().trim(from: 0, to: Double(score.total) / 100)
                    .stroke(Color.done, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(String(score.total)).font(.figure(.largeTitle))
            }
            .frame(width: 84, height: 84)
            .accessibilityElement()
            .accessibilityLabel(Text("Sleep score \(String(score.total)) of 100"))
            VStack(alignment: .leading, spacing: 6) {
                Text(label).font(.title3.weight(.semibold))
                Text("\(sleepDuration(night.asleep)) asleep").font(.subheadline)
            }
        }
        .card()
    }

    private var label: LocalizedStringKey {
        switch score.label {
        case .excellent: "Excellent"
        case .good: "Good"
        case .fair: "Fair"
        case .poor: "Poor"
        }
    }
}

/// Where the score's points came from.
private struct ScoreParts: View {
    let score: SleepScore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            part("Duration", score.duration, of: 50)
            if let bedtime = score.bedtime { part("Bedtime", bedtime, of: 30) }
            part("Interruptions", score.interruptions, of: 20)
        }
        .card()
    }

    private func part(_ title: LocalizedStringKey, _ points: Int, of total: Int) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(verbatim: "\(points)/\(total)").monospacedDigit()
        }
        .font(.subheadline)
    }
}

private struct StagesCard: View {
    let night: Night
    /// Where the finger is on the chart.
    @State private var scrubbed: Date?

    private static let order: [SleepStage] = [.awake, .rem, .core, .deep]

    /// Height on the chart: awake on top (3), deep at the bottom (0).
    private static func level(_ stage: SleepStage) -> Double {
        Double(order.count - 1 - (order.firstIndex(of: stage == .asleep ? .core : stage) ?? 2))
    }

    var body: some View {
        let segments = night.segments.filter { $0.stage != .inBed }.sorted { $0.start < $1.start }
        // Where one stage goes straight into another.
        let changes = zip(segments, segments.dropFirst()).filter { $0.stage != $1.stage && $1.start.timeIntervalSince($0.end) < 60 }
        let span = (segments.map(\.start).min() ?? night.bedtime)...(segments.map(\.end).max() ?? night.wake)
        let time = scrubbed.map { min(max($0, span.lowerBound), span.upperBound) }
        let picked = time.flatMap { segments.nearest(to: $0) }
        VStack(alignment: .leading, spacing: 12) {
            // In the header: the finger would cover a note on the chart. A fixed height, so nothing jumps.
            VStack(alignment: .leading, spacing: 0) {
                if let picked, let time {
                    Text(verbatim: "\(picked.stage.name) · \(clockTime(time))").font(.headline).foregroundStyle(picked.stage == .deep ? Color.done : picked.stage.color)
                    Text(verbatim: "\(sleepDuration(picked.end.timeIntervalSince(picked.start))) · \(clockTime(picked.start))–\(clockTime(picked.end))")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("Stages").font(.headline)
                }
            }
            .frame(height: 42, alignment: .topLeading)
            if night.hasStages {
                Chart {
                    ForEach(changes, id: \.1.start) { before, after in
                        RuleMark(
                            x: .value("Time", after.start),
                            yStart: .value("Stage", Self.level(before.stage)), yEnd: .value("Stage", Self.level(after.stage)))
                            .foregroundStyle(Color.secondary.opacity(0.4))
                            .lineStyle(StrokeStyle(lineWidth: 1))
                    }
                    ForEach(segments, id: \.start) { segment in
                        RectangleMark(
                            xStart: .value("Start", segment.start), xEnd: .value("End", segment.end),
                            yStart: .value("Stage", Self.level(segment.stage) - 0.3), yEnd: .value("Stage", Self.level(segment.stage) + 0.3))
                            .foregroundStyle(segment.stage.color)
                            .cornerRadius(6)
                            .opacity(picked == nil || picked == segment ? 1 : 0.35)
                    }
                    if let time {
                        RuleMark(x: .value("Time", time)).foregroundStyle(Color.plate).lineStyle(StrokeStyle(lineWidth: 1))
                    }
                }
                .chartXScale(domain: span)
                .chartYScale(domain: -0.5...3.5)
                .chartYAxis {
                    AxisMarks(values: [0.0, 1, 2, 3]) { value in
                        AxisValueLabel {
                            if let level = value.as(Double.self) { Text(Self.order[Self.order.count - 1 - Int(level)].name) }
                        }
                    }
                }
                .chartXAxis { AxisMarks(values: .stride(by: .hour, count: 2)) { _ in AxisValueLabel(format: .dateTime.hour()) } }
                .chartXSelection(value: $scrubbed)
                .sensoryFeedback(trigger: picked?.start) { _, new in new == nil ? nil : .selection }
                .frame(height: 150)
                .accessibilityHidden(true)
                HStack {
                    duration(.rem, night.rem)
                    Spacer()
                    duration(.core, night.core)
                    Spacer()
                    duration(.deep, night.deep)
                }
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            } else {
                Text("This night has no stages: it was recorded without an Apple Watch on the wrist.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private func clockTime(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    private func duration(_ stage: SleepStage, _ time: TimeInterval) -> some View {
        Text(verbatim: "\(stage.name) \(time.hoursAndMinutes)")
    }
}

private struct Interruptions: View {
    let night: Night

    var body: some View {
        HStack {
            Stat(title: "Awakenings", value: Text(String(night.awakenings)))
            if let wait = night.fallingAsleep {
                Stat(title: "Falling asleep", value: Text(sleepDuration(wait)))
            }
        }
        .card()
    }
}

extension NightVitals {
    /// The number as shown, or nil when the night doesn't have it.
    fileprivate func reading(_ kind: VitalNote.Kind) -> String? {
        switch kind {
        case .heartRate: heartRate.map { String(Int($0.rounded())) + " bpm" }
        case .hrv: hrv.map { String(Int($0.rounded())) + " ms" }
        case .respiratoryRate: respiratoryRate?.formatted(.number.precision(.fractionLength(1)))
        case .wristTemperature: wristTemperature.map { $0.formatted(.number.precision(.fractionLength(1))) + " °C" }
        case .oxygen: oxygen?.formatted(.percent.precision(.fractionLength(0)))
        }
    }
}

/// Up to four of the night's readings, the ones off their usual first in line for a place. A tap opens all of them.
private struct BodyCard: View {
    let night: Night
    let notes: [VitalNote]

    var body: some View {
        let kinds: [VitalNote.Kind] = [.heartRate, .hrv, .respiratoryRate, .wristTemperature, .oxygen]
        let measured = kinds.compactMap { kind in night.vitals?.reading(kind).map { (kind: kind, value: $0) } }
        let off = notes.map(\.kind)
        var spare = max(0, 4 - off.count)
        let shown = measured.filter { reading in
            if off.contains(reading.kind) { return true }
            spare -= 1
            return spare >= 0
        }.prefix(4)
        NavigationLink {
            Detail(title: "Your body at night") { VitalsCard(night: night, notes: notes) }
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Your body at night").font(.headline)
                    Spacer()
                    if !measured.isEmpty {
                        Text("\(measured.count - off.count) of \(measured.count) as usual").font(.footnote).foregroundStyle(.secondary)
                    }
                    Chevron()
                }
                if !shown.isEmpty {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
                        ForEach(shown, id: \.kind) { reading in
                            chip(reading.kind, reading.value, isOff: off.contains(reading.kind))
                        }
                    }
                }
            }
            .card()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func chip(_ kind: VitalNote.Kind, _ value: String, isOff: Bool) -> some View {
        let name: LocalizedStringKey = switch kind {
        case .heartRate: "Heart"
        case .hrv: "Variation"
        case .respiratoryRate: "Breathing"
        case .wristTemperature: "Temperature"
        case .oxygen: "Oxygen"
        }
        return VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.caption).foregroundStyle(isOff ? Color.partial : Color.secondary)
            Text(verbatim: value).font(.figure(.body)).foregroundStyle(isOff ? Color.partial : Color.primary)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isOff ? Color.partial.opacity(0.14) : Color.raised.opacity(0.6), in: .rect(cornerRadius: 14))
    }
}

private struct VitalsCard: View {
    let night: Night
    let notes: [VitalNote]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let vitals = night.vitals {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    if let bpm = vitals.heartRate {
                        row("Heart rate", String(Int(bpm.rounded())) + " bpm", .heartRate, extra: vitals.lowestHeartRate.map { String(localized: "Lowest \(Int($0.rounded()))") })
                    }
                    if let hrv = vitals.hrv { row("Heart rate variability", String(Int(hrv.rounded())) + " ms", .hrv) }
                    if let breaths = vitals.respiratoryRate?.formatted(.number.precision(.fractionLength(1))) {
                        row("Breathing", String(localized: "\(breaths) per minute"), .respiratoryRate)
                    }
                    if let temperature = vitals.wristTemperature {
                        row("Wrist temperature", temperature.formatted(.number.precision(.fractionLength(1))) + " °C", .wristTemperature)
                    }
                    if let oxygen = vitals.oxygen { row("Blood oxygen", oxygen.formatted(.percent.precision(.fractionLength(0))), .oxygen) }
                }
                advice
            } else {
                Text("The watch measured nothing else this night.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private func row(_ title: LocalizedStringKey, _ value: String, _ kind: VitalNote.Kind, extra: String? = nil) -> some View {
        let note = notes.first { $0.kind == kind }
        return GridRow {
            Text(title).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(value).font(.figure(.body)).foregroundStyle(note == nil ? Color.primary : .partial)
                if let note {
                    Text("Usual \(usual(note))").font(.caption).foregroundStyle(Color.partial)
                } else if let extra {
                    Text(extra).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .font(.subheadline)
    }

    private func usual(_ note: VitalNote) -> String {
        switch note.kind {
        case .oxygen: note.usual.formatted(.percent.precision(.fractionLength(0)))
        case .respiratoryRate, .wristTemperature: note.usual.formatted(.number.precision(.fractionLength(1)))
        case .heartRate, .hrv: String(Int(note.usual.rounded()))
        }
    }

    private var advice: some View {
        let text: LocalizedStringKey = switch VitalNote.advice(notes) {
        case .good: "Your body is as usual. Train as planned."
        case .watch: "Something is off its usual. Train, and listen to your body."
        case .rest: "Your body seems to be fighting something. Still leave home, but keep the workout light."
        }
        return Text(text).font(.subheadline).foregroundStyle(notes.isEmpty ? Color.secondary : .partial)
    }
}

/// How the watch woke the user.
private struct MorningCard: View {
    let record: WakeRecord?
    let up: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Waking up").font(.headline)
            if let record { morning(record) } else if let up {
                Text("Up at \(up.formatted(date: .omitted, time: .shortened))").font(.subheadline)
            }
        }
        .card()
    }

    @ViewBuilder
    private func morning(_ record: WakeRecord) -> some View {
        if let rang = record.rangAt?.formatted(date: .omitted, time: .shortened) {
            if record.reason == .deadline {
                Text("The watch woke you at \(rang), at the end of the window.").font(.subheadline)
            } else {
                Text("The watch woke you at \(rang), in light sleep.").font(.subheadline)
            }
        }
        if let up = record.upAt {
            let from = record.rangAt ?? record.stoppedAt ?? up
            Text("Up at \(up.formatted(date: .omitted, time: .shortened)), \(sleepDuration(up.timeIntervalSince(from))) later").font(.subheadline)
        } else {
            Text("The watch didn't see you get up.").font(.subheadline).foregroundStyle(Color.partial)
        }
        if !record.dozed.isEmpty { Text("Went back to bed \(record.dozed.count) times").font(.footnote).foregroundStyle(Color.partial) }
        if record.offWrist { Text("The watch was off the wrist for a while.").font(.footnote).foregroundStyle(Color.partial) }
    }
}

/// The last two weeks, against the target.
private struct TrendCard: View {
    let nights: [Night]
    let until: String
    @Environment(Library.self) private var library
    /// Where the finger is on the chart.
    @State private var scrubbed: Date?

    private static func recent(_ nights: [Night], until: String) -> ArraySlice<Night> {
        nights.filter { $0.day <= until }.suffix(14)
    }

    static func average(_ nights: [Night], until: String) -> TimeInterval {
        let recent = recent(nights, until: until)
        return recent.isEmpty ? 0 : recent.reduce(0) { $0 + $1.asleep } / Double(recent.count)
    }

    var body: some View {
        let recent = Self.recent(nights, until: until)
        let average = Self.average(nights, until: until)
        let debt = Sleep.debt(nights, until: until)
        let calendar = Calendar.current
        let first = calendar.startOfDay(for: recent.first?.wake ?? .now)
        let end = calendar.startOfDay(for: recent.last?.wake ?? .now).addingTimeInterval(86400)
        let hours = max(Sleep.target, recent.map(\.asleep).max() ?? 0) / 3600
        // Each bar fills its day, so the finger is on the night whose noon is nearest.
        let picked = scrubbed.flatMap { date in
            recent.min {
                abs(calendar.startOfDay(for: $0.wake).timeIntervalSince(date) + 43200)
                    < abs(calendar.startOfDay(for: $1.wake).timeIntervalSince(date) + 43200)
            }
        }
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                if let picked {
                    let gap = picked.asleep - Sleep.target
                    Text(picked.wake, format: .dateTime.weekday().day().month()).font(.headline)
                    HStack(spacing: 4) {
                        Text(verbatim: "\(sleepDuration(picked.asleep)) ·")
                        if gap < 0 {
                            Text("\(sleepDuration(-gap)) below target").foregroundStyle(Color.partial)
                        } else {
                            Text("\(sleepDuration(gap)) above target")
                        }
                    }
                    .font(.footnote).foregroundStyle(.secondary)
                } else {
                    NavigationLink {
                        Detail(title: "Last two weeks") {
                            HStack {
                                Stat(title: "Average", value: Text(sleepDuration(average)), font: .figure(.title2))
                                Stat(title: "Debt, 7 nights", value: Text(sleepDuration(debt)), font: .figure(.title2),
                                     color: debt > 3600 ? .partial : .primary)
                            }
                            .card()
                            TrainingCard(result: SleepAndTraining.compare(nights: nights, workouts: library.workouts))
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("Last two weeks").font(.headline)
                                Text("Average \(sleepDuration(average))").font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Chevron()
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(height: 44, alignment: .topLeading)
            Chart {
                ForEach(Array(recent)) { night in
                    BarMark(x: .value("Night", night.wake, unit: .day), y: .value("Hours", night.asleep / 3600), width: .ratio(0.6))
                        .foregroundStyle(night.asleep >= Sleep.target ? Color.done : Color.partial.opacity(0.55))
                        // More than half the bar's width, so both ends are round.
                        .cornerRadius(12)
                        .opacity(picked == nil || picked?.day == night.day ? 1 : 0.35)
                }
                RuleMark(y: .value("Target", Sleep.target / 3600))
                    .foregroundStyle(Color.plate.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .chartXScale(domain: first...end)
            .chartYScale(domain: 0...hours.rounded(.up))
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisValueLabel(format: .dateTime.day()) } }
            .chartXSelection(value: $scrubbed)
            .sensoryFeedback(trigger: picked?.day) { _, new in new == nil ? nil : .selection }
            .frame(height: 140)
            .accessibilityHidden(true)
        }
        .card()
    }
}

/// What only Lift can show: how much more is lifted after a full night.
private struct TrainingCard: View {
    let result: SleepAndTraining?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sleep and training").font(.headline)
            if let result {
                let change = result.afterFull / max(result.afterShort, 0.01) - 1
                let percent = abs(change).formatted(.percent.precision(.fractionLength(0)))
                if change >= 0 {
                    Text("After nights of 7 hours or more you lift \(percent) more than after nights under 6 hours.")
                } else {
                    Text("After nights under 6 hours you lifted \(percent) more. Few workouts so far: this changes as more come in.")
                }
                Text("Volume compared with the same routine, \(result.fullCount) and \(result.shortCount) workouts.").font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("Once there are two workouts after a full night and two after a short one, Kilo compares how much you lift.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .card()
    }
}
