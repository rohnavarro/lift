import AlarmKit
import FamilyControls
import SwiftUI

/// Settings for the wake-up: permissions, the next alarm and the apps that stay open.
struct WakeSection: View {
    static var isReady: Bool {
        WakeShared.isDemo || (AuthorizationCenter.shared.authorizationStatus == .approved && AlarmManager.shared.authorizationState == .authorized)
    }

    @ObservedObject private var screenTime = AuthorizationCenter.shared
    @State private var allowed = WakeShared.allowed
    @State private var picking = false
    @State private var failed = false
    @State private var alarmsAllowed = AlarmManager.shared.authorizationState == .authorized
    @State private var windowStart = Calendar.current.startOfDay(for: .now).addingTimeInterval(TimeInterval(WakeShared.wakeWindow.lowerBound * 60))
    @State private var windowLength = WakeShared.wakeWindow.upperBound - WakeShared.wakeWindow.lowerBound
    @State private var smart = WakeAlarm.smartWindow
    @State private var checks = WakeAlarm.checksGettingUp

    private var ready: Bool { WakeShared.isDemo || (screenTime.authorizationStatus == .approved && alarmsAllowed) }

    var body: some View {
        Section {
            if !ready {
                MainButton("Turn on wake-up") { Task { await turnOn() } }
                if failed { Text("Screen Time wasn't allowed. Try again.").foregroundStyle(Color.partial) }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Next alarm").font(.headline).foregroundStyle(.secondary)
                    if let alarm = WakeShared.alarm {
                        Text(alarm, format: .dateTime.hour().minute()).font(.poster(80))
                        Text(alarm, format: .dateTime.weekday(.wide)).font(.headline)
                    } else {
                        Text("No alarm: rest day, vacation or day done")
                    }
                }
                .accessibilityElement(children: .combine)
                DatePicker("Wake up from", selection: $windowStart, displayedComponents: .hourAndMinute)
                Picker("Window", selection: $windowLength) {
                    Text("Exact time").tag(0)
                    ForEach([15, 30, 45, 60], id: \.self) { Text("\($0) min").tag($0) }
                }
                // On the button, not the Section: a Section hands its modifiers to every row, and several pickers on one binding close at once.
                Button("Apps open in the morning") { picking = true }
                    .familyActivityPicker(isPresented: $picking, selection: $allowed)
                Text("Apps chosen: \(allowed.applicationTokens.count)").foregroundStyle(.secondary)
                if allowed.applicationTokens.isEmpty {
                    Text("Choose Discord, WhatsApp, Spotify and Kilo, or every app stays locked.").foregroundStyle(Color.partial)
                }
            }
        } footer: {
            Text("The same time every day: inside the window, the watch wakes you in light sleep, and the alarm rings at its end at the latest. Until you leave home, only the apps you choose stay open. The oath needs the front camera; the image never leaves the iPhone.")
        }
        .onChange(of: allowed) { WakeShared.allowed = allowed }
        .onChange(of: windowStart) { saveWindow() }
        .onChange(of: windowLength) { saveWindow() }

        // The watch plan needs only the alarm, so these work even if Screen Time was refused.
        if alarmsAllowed || WakeShared.isDemo {
            Section {
                Toggle("Smart alarm on the watch", isOn: $smart)
            } footer: {
                Text("In the 30 minutes before the alarm, the watch vibrates when you move in light sleep.")
            }
            .onChange(of: smart) { WakeAlarm.smartWindow = smart }
            Section {
                Toggle("Prove I got up", isOn: $checks)
            } footer: {
                Text("After the alarm, the watch waits for steps, an awake heart and the watch on your wrist. Until then the iPhone alarm still rings, and it buzzes again if you go back to bed.")
            }
            .onChange(of: checks) { WakeAlarm.checksGettingUp = checks }
        }
    }

    private func saveWindow() {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: windowStart)
        let start = (parts.hour ?? 8) * 60 + (parts.minute ?? 0)
        WakeShared.wakeWindow = start...start + windowLength
        Task { await WakeAlarm.reschedule() }
    }

    private func turnOn() async {
        alarmsAllowed = await WakeAlarm.requestAuthorization()
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            failed = false
            await WakeAlarm.reschedule()
        } catch {
            failed = true
        }
    }
}
