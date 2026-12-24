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
    /// The night's numbers and charts have come on screen.
    @State private var isIn = false
    /// The side the next night slides in from.
    @State private var slideFrom = Edge.trailing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var night: Night? { sleep.nights.first { $0.day == shown } ?? sleep.nights.last }

    var body: some View {
        _ = visits
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    if let night {
                        let score = sleep.scores[night.day] ?? SleepScore(night, previous: sleep.nights)
                        Headline(night: night, score: score, isIn: isIn, bed: bedTonight)
                            .arriving($isIn)
                        ZStack {
                            Stages(night: night, isIn: isIn)
                                .id(night.day)
                                .transition(.push(from: slideFrom))
                        }
                        Trend(nights: sleep.nights, until: night.day, isIn: isIn)
                        VStack(spacing: 0) {
                            Divider()
                            BodyRow(night: night, notes: VitalNote.notes(for: night, previous: sleep.nights))
                            Divider()
                            TwoWeeksRow(nights: sleep.nights, until: night.day)
                            Divider()
                            thisNight(night, score)
                            Divider()
                        }
                        .padding(.horizontal, 20)
                    } else if sleep.hasLoaded {
                        empty
                    }
                    nextAlarm
                }
                .padding(.vertical)
            }
            .modifier(NightSky())
            .screen(.sleep)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let night {
                    ToolbarItem(placement: .principal) { picker(night) }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showsWake = true } label: { Label("Wake up", systemImage: "alarm") }
                }
            }
            .sheet(isPresented: $showsWake, onDismiss: { visits += 1 }) { SettingsView(page: .wake) }
            .refreshable { await sleep.load() }
            .task { await sleep.load() }
        }
    }

    private func thisNight(_ night: Night, _ score: SleepScore) -> some View {
        NavigationLink {
            Detail(title: "This night") {
                ScoreParts(score: score)
                Interruptions(night: night)
                let record = sleep.mornings.last { $0.day == night.day }
                let up = WakeAlarm.gotUp[night.day]
                if record != nil || up != nil { Morning(record: record, up: up) }
            }
        } label: {
            RowTitle(title: "This night")
                .frame(minHeight: 56)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// When to be in bed for the next alarm.
    private static func inBed(by next: Date) -> Date { next.addingTimeInterval(-Sleep.target - Wake.fallingAsleep) }

    /// Tonight's bedtime, from an hour and a half before it until the alarm.
    private var bedTonight: Date? {
        guard let next = WakeAlarm.nextAlarm else { return nil }
        let bed = Self.inBed(by: next)
        return (bed.addingTimeInterval(-90 * 60)..<next).contains(.now) ? bed : nil
    }

    @ViewBuilder private var nextAlarm: some View {
        if let next = WakeAlarm.nextAlarm {
            let bed = Self.inBed(by: next)
            VStack(spacing: 4) {
                Text("Next alarm \(next.formatted(.dateTime.weekday().hour().minute())) · in bed by \(bed.formatted(date: .omitted, time: .shortened))")
                    .foregroundStyle(.secondary)
                if WakeAlarm.watchArmedFor != next {
                    Text("Open Kilo on the watch tonight so it can wake you.").foregroundStyle(Color.partial)
                }
            }
            .font(.footnote)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal)
        }
    }

    private func picker(_ night: Night) -> some View {
        let days = sleep.nights.map(\.day)
        let index = days.firstIndex(of: night.day) ?? days.count - 1
        return HStack(spacing: 4) {
            Button { go(to: days[index - 1], from: .leading) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                .disabled(index == 0)
                .accessibilityLabel("Previous night")
            Group {
                if night.day == Days.key(.now) {
                    Text("Last night")
                } else {
                    Text(night.wake, format: .dateTime.weekday().day().month())
                }
            }
            .font(.headline)
            .contentTransition(.numericText())
            Button { go(to: days[index + 1], from: .trailing) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                .disabled(index == days.count - 1)
                .accessibilityLabel("Next night")
        }
        .foregroundStyle(.white)
        .sensoryFeedback(.selection, trigger: night.day)
    }

    private func go(to day: String, from edge: Edge) {
        slideFrom = edge
        // One turn later, so the night leaving already knows which way to go.
        Task { withAnimation(reduceMotion || Moving.isFrozen ? nil : .snappy(duration: 0.35)) { shown = day } }
    }

    /// No night yet: Kilo asleep under the sky, and the way in.
    private var empty: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 0) {
                Mascot(mood: .sleepy).frame(width: 140)
                Divider()
            }
            .padding(.top, 90).padding(.bottom, 8)
            Text("Sleep with your Apple Watch").font(.poster(44))
            Text("Kilo reads your nights from Apple Health: the stages, your heart and your breathing. Turn on Sleep in the Health app and wear the watch to bed.")
                .foregroundStyle(.secondary)
            if sleep.isLoading {
                ProgressView()
            } else {
                Button("Allow Apple Health") { Task { await sleep.load() } }.buttonStyle(PillButtonStyle(isPrimary: true))
            }
        }
        .padding(.horizontal, 20)
    }
}

/// A few stars behind the top of the screen. They twinkle slowly and lag behind the scroll.
private struct NightSky: ViewModifier {
    @State private var scrolled: CGFloat = 0
    @State private var onScreen = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let still = reduceMotion || Moving.isFrozen
        content
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in scrolled = y }
            .onAppear { onScreen = true }
            .onDisappear { onScreen = false }
            .background(alignment: .top) {
                // Past 1100 points of scroll the sky is gone.
                TimelineView(.animation(minimumInterval: 1.0 / 12, paused: still || !onScreen || scenePhase != .active || scrolled > 1100)) { timeline in
                    stars(at: still ? 0 : timeline.date.timeIntervalSinceReferenceDate)
                }
                .frame(height: 380)
                .offset(y: -scrolled * 0.35)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            }
    }

    private func stars(at time: TimeInterval) -> some View {
        Canvas { context, size in
            for i in 1...48 {
                // An even scatter that is the same every time.
                let n = Double(i)
                let x = (n * 0.7548776662).truncatingRemainder(dividingBy: 1)
                let y = (n * 0.5698402909).truncatingRemainder(dividingBy: 1)
                let side = 1 + (n * 0.618034).truncatingRemainder(dividingBy: 1) * 1.6
                let glow = 0.5 + 0.5 * sin(time * (0.5 + x * 0.8) + n * 2.4)
                context.fill(
                    Path(ellipseIn: CGRect(x: x * size.width, y: y * size.height, width: side, height: side)),
                    with: .color(.white.opacity((1 - y) * (0.2 + 0.45 * glow))))
            }
        }
    }
}

extension View {
    /// Like `entering`, but set once the screen is up: a first chart render or a lazy row would swallow the animation.
    func arriving(_ isIn: Binding<Bool>) -> some View {
        task {
            if !Moving.isFrozen { try? await Task.sleep(for: .milliseconds(250)) }
            if !Task.isCancelled { isIn.wrappedValue = true }
        }
        .onDisappear { isIn.wrappedValue = false }
    }
}

/// A number that counts to its new value.
struct Counting: View {
    let value: Double
    /// False before the screen is up: the number waits at `start`.
    var from = true
    var start = 0.0
    var duration = 0.7
    var delay = 0.0
    let text: (Double) -> String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shown = from ? value : start
        // The final number holds the room; the one counting never wraps or cuts inside it.
        Text(verbatim: text(value))
            .hidden()
            .overlay(alignment: .leading) {
                Digits(value: shown, text: text)
                    .fixedSize()
                    .contentTransition(.identity)
                    .animation(reduceMotion || Moving.isFrozen ? nil : .easeOut(duration: duration).delay(delay), value: shown)
            }
    }

    private struct Digits: View, Animatable {
        var value: Double
        let text: (Double) -> String

        var animatableData: Double {
            get { value }
            set { value = newValue }
        }

        var body: some View { Text(verbatim: text(value)) }
    }
}

/// "7 h 35 min", in the user's language.
func sleepDuration(_ seconds: TimeInterval) -> String {
    Duration.seconds((seconds / 60).rounded() * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
}

extension SleepStage {
    /// Blues, lighter the lighter the sleep; awake is chalk.
    var color: Color {
        switch self {
        case .awake: .plate
        case .rem: Color(hex: 0xB4D5FF)
        case .core, .asleep: .sky
        case .deep: Color(hex: 0x2563EB)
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
            VStack(spacing: 0) { content }.padding(.horizontal, 20)
        }
        .screen(.sleep)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private extension View {
    /// A part of a pushed screen: flat on it, a thin line under.
    func part() -> some View {
        padding(.vertical, 18).frame(maxWidth: .infinity, alignment: .leading).overlay(alignment: .bottom) { Divider() }
    }
}

private struct RowTitle: View {
    let title: LocalizedStringKey
    var detail: Text?

    var body: some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            detail?.font(.footnote).foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
        }
    }
}

/// "6h49": short enough to be read from across the room.
private func compact(_ seconds: TimeInterval) -> String {
    let minutes = Int((seconds / 60).rounded())
    return "\(minutes / 60)h" + String(format: "%02d", minutes % 60)
}

/// How long, and the verdict in one line.
private struct Headline: View {
    let night: Night
    let score: SleepScore
    let isIn: Bool
    /// Tonight's bedtime, late in the evening.
    let bed: Date?
    @State private var taps = 0

    var body: some View {
        let good = night.asleep >= 6 * 3600 && (score.label == .good || score.label == .excellent)
        let verdict = switch score.label {
        case .excellent: String(localized: "Excellent")
        case .good: String(localized: "Good")
        case .fair: String(localized: "Fair")
        case .poor: String(localized: "Poor")
        }
        VStack(alignment: .leading, spacing: 0) {
            Counting(value: night.asleep, from: isIn, text: compact)
                .font(.poster(130))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityLabel(Text("\(sleepDuration(night.asleep)) asleep"))
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(verbatim: "\(verdict) ·")
                        Text("Score \(score.total)").contentTransition(.numericText())
                    }
                    .font(.title3.weight(.semibold))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: "\(verdict). " + String(localized: "Sleep score \(String(score.total)) of 100")))
                    if let bed {
                        Text("Bed by \(bed.formatted(date: .omitted, time: .shortened))").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.bottom, 8)
                Spacer()
                Button { taps += 1 } label: {
                    Mascot(mood: good && bed == nil ? .happy : .sleepy)
                        .frame(width: 72)
                        .kiloMove(good ? .lift : .nag, on: taps)
                        // The drawing keeps a hair of room under its feet.
                        .offset(y: 1.5)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.impact, trigger: taps)
                .accessibilityLabel(Text(verbatim: "Kilo"))
                .accessibilityIdentifier("sleep-kilo")
            }
            Divider()
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .animation(.spring, value: night.day)
    }
}

/// Where the score's points came from.
private struct ScoreParts: View {
    let score: SleepScore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            row("Duration", score.duration, of: 50)
            if let bedtime = score.bedtime { row("Bedtime", bedtime, of: 30) }
            row("Interruptions", score.interruptions, of: 20)
        }
        .part()
    }

    private func row(_ title: LocalizedStringKey, _ points: Int, of total: Int) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(verbatim: "\(points)/\(total)").font(.figure(.title3))
        }
    }
}

/// The hypnogram edge to edge, with the night's two ends under it and the time in each stage.
private struct Stages: View {
    let night: Night
    let isIn: Bool
    /// Where the finger is on the chart.
    @State private var scrubbed: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
        VStack(alignment: .leading, spacing: 8) {
            if night.hasStages {
                // Above the chart: the finger would cover a note on it. A fixed height, so nothing jumps.
                VStack(alignment: .leading, spacing: 0) {
                    if let picked, let time {
                        Text(verbatim: "\(picked.stage.name) · \(clockTime(time))").font(.headline).foregroundStyle(picked.stage.color)
                        Text(verbatim: "\(sleepDuration(picked.end.timeIntervalSince(picked.start))) · \(clockTime(picked.start))–\(clockTime(picked.end))")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 40, maxHeight: 40, alignment: .topLeading)
                .padding(.horizontal, 20)
                Chart {
                    ForEach(changes, id: \.1.start) { before, after in
                        RuleMark(
                            x: .value("Time", after.start),
                            yStart: .value("Stage", Self.level(before.stage)), yEnd: .value("Stage", Self.level(after.stage)))
                            .foregroundStyle(Color.sky.opacity(0.25))
                            .lineStyle(StrokeStyle(lineWidth: 1))
                    }
                    ForEach(segments, id: \.start) { segment in
                        RectangleMark(
                            xStart: .value("Start", segment.start), xEnd: .value("End", segment.end),
                            yStart: .value("Stage", Self.level(segment.stage) - 0.42), yEnd: .value("Stage", Self.level(segment.stage) + 0.42))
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
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartXSelection(value: $scrubbed)
                .sensoryFeedback(trigger: picked?.start) { _, new in new == nil ? nil : .selection }
                .frame(height: 150)
                // The night passes from left to right.
                .mask(alignment: .leading) {
                    Rectangle()
                        .scaleEffect(x: isIn ? 1 : 0, anchor: .leading)
                        .animation(reduceMotion || Moving.isFrozen ? nil : .easeInOut(duration: 0.8), value: isIn)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Stages"))
                .accessibilityIdentifier("stages")
            }
            HStack {
                Text(verbatim: clockTime(night.bedtime))
                Spacer()
                Text(verbatim: clockTime(night.wake))
            }
            .font(.footnote.monospacedDigit())
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
            if night.hasStages {
                HStack(alignment: .top, spacing: 28) {
                    total(.rem, night.rem)
                    total(.core, night.core)
                    total(.deep, night.deep)
                }
                .padding(.horizontal, 20).padding(.top, 14)
            } else {
                Text("This night has no stages: it was recorded without an Apple Watch on the wrist.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 20)
            }
        }
    }

    private func clockTime(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    private func total(_ stage: SleepStage, _ time: TimeInterval) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Capsule().fill(stage.color).frame(width: 28, height: 6)
            Counting(value: time, from: isIn, duration: 0.5, delay: 0.3, text: compact).font(.poster(34))
            Text(verbatim: stage.name).font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct Interruptions: View {
    let night: Night

    var body: some View {
        HStack {
            Stat(title: "Awakenings", value: Text(String(night.awakenings)), font: .figure(.title2))
            if let wait = night.fallingAsleep {
                Stat(title: "Falling asleep", value: Text(sleepDuration(wait)), font: .figure(.title2))
            }
        }
        .part()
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
private struct BodyRow: View {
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
            Detail(title: "Your body at night") { Vitals(night: night, notes: notes) }
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                RowTitle(
                    title: "Your body at night",
                    detail: measured.isEmpty ? nil : Text("\(measured.count - off.count) of \(measured.count) as usual"))
                if !shown.isEmpty {
                    HStack(alignment: .top) {
                        ForEach(shown, id: \.kind) { item in
                            reading(item.kind, item.value, isOff: off.contains(item.kind))
                        }
                    }
                }
            }
            .padding(.vertical, 16)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func reading(_ kind: VitalNote.Kind, _ value: String, isOff: Bool) -> some View {
        let name: LocalizedStringKey = switch kind {
        case .heartRate: "Heart"
        case .hrv: "Variation"
        case .respiratoryRate: "Breathing"
        case .wristTemperature: "Temperature"
        case .oxygen: "Oxygen"
        }
        return VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value).font(.figure(.title3)).foregroundStyle(isOff ? Color.partial : .primary)
            Text(name).font(.caption).foregroundStyle(isOff ? Color.partial : .secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Vitals: View {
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
        .part()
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
private struct Morning: View {
    let record: WakeRecord?
    let up: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Waking up").font(.headline)
            if let record { morning(record) } else if let up {
                Text("Up at \(up.formatted(date: .omitted, time: .shortened))").font(.subheadline)
            }
        }
        .part()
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

private func recent(_ nights: [Night], until: String) -> [Night] {
    Array(nights.filter { $0.day <= until }.suffix(14))
}

private func average(_ nights: [Night]) -> TimeInterval {
    nights.isEmpty ? 0 : nights.reduce(0) { $0 + $1.asleep } / Double(nights.count)
}

/// The last two weeks against the target: the debt in a sentence, and a bar a night.
private struct Trend: View {
    let nights: [Night]
    let until: String
    let isIn: Bool
    /// Where the finger is on the chart.
    @State private var scrubbed: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How far bar `index` has grown: each starts a little after the one before it.
    private static func grown(_ progress: Double, _ index: Int, of count: Int) -> Double {
        min(1, max(0, (progress * Double(count + 3) - Double(index)) / 4))
    }

    var body: some View {
        let fortnight = recent(nights, until: until)
        let debt = Sleep.debt(nights, until: until, days: 14)
        let calendar = Calendar.current
        let first = calendar.startOfDay(for: fortnight.first?.wake ?? .now)
        let end = calendar.startOfDay(for: fortnight.last?.wake ?? .now).addingTimeInterval(86400)
        let hours = max(Sleep.target, fortnight.map(\.asleep).max() ?? 0) / 3600
        // Each bar fills its day, so the finger is on the night whose noon is nearest.
        let picked = scrubbed.flatMap { date in
            fortnight.min {
                abs(calendar.startOfDay(for: $0.wake).timeIntervalSince(date) + 43200)
                    < abs(calendar.startOfDay(for: $1.wake).timeIntervalSince(date) + 43200)
            }
        }
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                if let picked {
                    let gap = picked.asleep - Sleep.target
                    Text(picked.wake, format: .dateTime.weekday().day().month()).font(.poster(28))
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
                    Text("Average \(sleepDuration(average(fortnight)))").font(.poster(28))
                    Group {
                        if debt < 60 {
                            Text("Nothing short of the target in the last two weeks")
                        } else {
                            Text("\(sleepDuration(debt)) short of the target in the last two weeks")
                        }
                    }
                    .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(height: 52, alignment: .topLeading)
            Growing(progress: isIn ? 1 : 0) { progress in
                Chart {
                    ForEach(Array(fortnight.enumerated()), id: \.element.day) { index, night in
                        BarMark(x: .value("Night", night.wake, unit: .day), y: .value("Hours", night.asleep / 3600 * Self.grown(progress, index, of: fortnight.count)), width: .ratio(0.75))
                            .foregroundStyle(night.day == (picked?.day ?? until) ? Subject.sleep.color : Subject.sleep.fill)
                            .cornerRadius(5)
                    }
                    RuleMark(y: .value("Target", Sleep.target / 3600))
                        .foregroundStyle(Color.plate.opacity(0.35))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                .chartXScale(domain: first...end)
                .chartYScale(domain: 0...hours.rounded(.up))
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartXSelection(value: $scrubbed)
                .sensoryFeedback(trigger: picked?.day) { _, new in new == nil ? nil : .selection }
            }
            .animation(reduceMotion || Moving.isFrozen ? nil : .linear(duration: 0.8).delay(0.1), value: isIn)
            .frame(height: 120)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 20)
    }
}

/// Draws its content at each step of `progress`, for charts that don't animate their marks one by one.
private struct Growing<Content: View>: View, Animatable {
    var progress: Double
    @ViewBuilder let content: (Double) -> Content

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View { content(progress) }
}

/// The average, the week's debt and sleep against training, behind a tap.
private struct TwoWeeksRow: View {
    let nights: [Night]
    let until: String

    var body: some View {
        NavigationLink {
            let debt = Sleep.debt(nights, until: until)
            Detail(title: "Last two weeks") {
                HStack {
                    Stat(title: "Average", value: Text(sleepDuration(average(recent(nights, until: until)))), font: .figure(.title2))
                    Stat(title: "Debt, 7 nights", value: Text(sleepDuration(debt)), font: .figure(.title2),
                         color: debt > 3600 ? .partial : .primary)
                }
                .part()
                Training(nights: nights)
            }
        } label: {
            RowTitle(title: "Last two weeks")
                .frame(minHeight: 56)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// What only Lift can show: how much more is lifted after a full night.
private struct Training: View {
    let nights: [Night]
    @Environment(Library.self) private var library
    /// Goes over every workout, so it is worked out once; the outer nil is "not yet".
    @State private var result: SleepAndTraining??

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sleep and training").font(.headline)
            if case .some(let result?) = result {
                let change = result.afterFull / max(result.afterShort, 0.01) - 1
                let percent = abs(change).formatted(.percent.precision(.fractionLength(0)))
                if change >= 0 {
                    Text("After nights of 7 hours or more you lift \(percent) more than after nights under 6 hours.")
                } else {
                    Text("After nights under 6 hours you lifted \(percent) more. Few workouts so far: this changes as more come in.")
                }
                Text("Volume compared with the same routine, \(result.fullCount) and \(result.shortCount) workouts.").font(.footnote).foregroundStyle(.secondary)
            } else if result != nil {
                Text("Once there are two workouts after a full night and two after a short one, Kilo compares how much you lift.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .part()
        .task { result = .some(SleepAndTraining.compare(nights: nights, workouts: library.workouts)) }
    }
}
