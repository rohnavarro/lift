import DeviceActivity

/// The app schedules the "wake" activity; the system wakes this extension at its start and end.
final class WakeMonitor: DeviceActivityMonitor {
    override func intervalDidStart(for activity: DeviceActivityName) {
        WakeShared.refresh()
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        WakeShared.shield.clearAllSettings()
    }
}
