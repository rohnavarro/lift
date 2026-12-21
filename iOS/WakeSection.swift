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

    private var ready: Bool { WakeShared.isDemo || (screenTime.authorizationStatus == .approved && alarmsAllowed) }

    var body: some View {
        Section {
            if !ready {
                Button("Turn on wake-up") { Task { await turnOn() } }
                if failed { Text("Screen Time wasn't allowed. Try again.").foregroundStyle(.orange) }
            } else {
                LabeledContent("Next alarm") {
                    if let alarm = WakeShared.alarm {
                        Text(alarm, format: .dateTime.weekday().hour().minute())
                    } else {
                        Text("No alarm: rest day, vacation or day done")
                    }
                }
                // On the button, not the Section: a Section hands its modifiers to every row, and several pickers on one binding close at once.
                Button("Apps open in the morning") { picking = true }
                    .familyActivityPicker(isPresented: $picking, selection: $allowed)
                Text("Apps chosen: \(allowed.applicationTokens.count)").foregroundStyle(.secondary)
                if allowed.applicationTokens.isEmpty {
                    Text("Choose Discord, WhatsApp, Spotify and Kilo, or every app stays locked.").foregroundStyle(.orange)
                }
            }
        } footer: {
            Text("The alarm rings between 8 and 12, and until you leave home only the apps you choose stay open. The oath uses the front camera; the image never leaves the iPhone.")
        }
        .onChange(of: allowed) { WakeShared.allowed = allowed }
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
