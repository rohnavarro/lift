import Core
import CoreBluetooth
import Foundation
import Observation
import UserNotifications

/// Reads the Relaxmedic bathroom scale whenever someone steps on it, with Lift in the background.
///
/// Once the scale was found, a pending connection waits for it with no timeout, and iOS wakes Lift when it
/// turns on. Lift closed from the app switcher is not woken again until it is opened.
@MainActor
@Observable
final class BathroomScale: NSObject {
    enum Status { case off, noBluetooth, searching, waiting, measuring(kg: Double) }

    static let enabledKey = "scaleEnabled"
    private static let scaleKey = "scaleIdentifier"
    static let url = URL.documentsDirectory.appending(path: "weighings.json")

    /// UI tests: a few weighings over the last weeks, and no Bluetooth.
    private static let isSample = CommandLine.arguments.contains("-scaleSample")

    private(set) var status = isSample ? Status.waiting : .off
    private(set) var weighings = isSample ? sample : []
    /// The file was read: before that, nothing is saved over it.
    @ObservationIgnored private var isRead = isSample
    /// Turned on, whether or not the scale was found yet.
    var isOn: Bool { if case .off = status { false } else { true } }
    /// Sends the new weighing to the server.
    @ObservationIgnored var onWeighing: () -> Void = {}

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var scale: CBPeripheral?
    @ObservationIgnored private var link = RelaxmedicProtocol()
    @ObservationIgnored private var lastResult: Double?

    override init() {
        super.init()
        Task { take(await Task.detached { Self.stored() }.value) }
        // Here at launch: iOS relaunches Lift in the background for the scale and hands it back only to this identifier.
        if !Self.isSample, UserDefaults.standard.bool(forKey: Self.enabledKey) { start() }
    }

    private nonisolated static func stored() -> [Weighing] {
        (try? JSONDecoder().decode([Weighing].self, from: Data(contentsOf: url))) ?? []
    }

    private func take(_ stored: [Weighing]) {
        guard !isRead else { return }
        weighings = stored
        isRead = true
    }

    /// For what can't wait for the read at launch: a weighing that arrives, or one being deleted.
    private func readNow() {
        if !isRead { take(Self.stored()) }
    }

    func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
        if on {
            start()
        } else {
            if let scale { central?.cancelPeripheralConnection(scale) }
            central?.stopScan()
            central = nil
            scale = nil
            status = .off
        }
    }

    /// Looks for a new scale, for when it was replaced.
    func forget() {
        UserDefaults.standard.removeObject(forKey: Self.scaleKey)
        if let scale { central?.cancelPeripheralConnection(scale) }
        scale = nil
        connect()
    }

    /// Asked while the Body screen is open: a weighing arrives in the background, where Health can't show its sheet.
    func askHealth() async {
        // Not for UI tests: the sheet would cover the screen.
        guard isOn, !Self.isSample else { return }
        await HealthFood.authorize()
    }

    private func start() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: nil, options: [CBCentralManagerOptionRestoreIdentifierKey: "dev.rodrigonava.lift.scale"])
    }

    private func connect() {
        guard let central, central.state == .poweredOn else { return }
        if scale == nil, let id = UserDefaults.standard.string(forKey: Self.scaleKey).flatMap(UUID.init(uuidString:)) {
            scale = central.retrievePeripherals(withIdentifiers: [id]).first
        }
        if let scale {
            scale.delegate = self
            if scale.state == .disconnected { central.connect(scale) }
            status = .waiting
        } else {
            // In the background iOS only scans for a named service.
            central.scanForPeripherals(withServices: [CBUUID(string: RelaxmedicProtocol.service)])
            status = .searching
        }
    }

    private func write(_ frame: [UInt8]) {
        guard let scale, let characteristic = characteristic(RelaxmedicProtocol.write) else { return }
        scale.writeValue(Data(frame), for: characteristic, type: .withResponse)
    }

    private func characteristic(_ id: String) -> CBCharacteristic? {
        scale?.services?.first { $0.uuid == CBUUID(string: RelaxmedicProtocol.service) }?
            .characteristics?.first { $0.uuid == CBUUID(string: id) }
    }

    private func save(kg: Double, impedances: [Double]) {
        let composition = Wla25.compute(
            heightCm: ScaleProfile.heightCm, weightKg: kg, impedances: impedances, age: ScaleProfile.age ?? 0, male: ScaleProfile.male)
        readNow()
        // One decimal, as the scale shows it.
        weighings.append(Weighing(date: .now, weightKg: (kg * 10).rounded() / 10, impedances: impedances, composition: composition))
        store()
        let weighing = weighings.last!
        Task { await HealthFood.save(weighing) }
        notify(weighing)
    }

    func delete(_ weighing: Weighing) {
        readNow()
        weighings.removeAll { $0.date == weighing.date }
        store()
        Task { await HealthFood.delete(weighing) }
    }

    private func store() {
        // Lost only if the disk is full; the next change writes everything again.
        try? JSONEncoder().encode(weighings).write(to: Self.url, options: .atomic)
        onWeighing()
    }

    private func notify(_ weighing: Weighing) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Weight saved")
        if let fat = weighing.composition?.fatPercent {
            let percent = (fat / 100).formatted(.percent.precision(.fractionLength(1)))
            content.body = String(localized: "Body fat \(percent), weight \(weighing.weightKg.kilograms)")
        } else {
            content.body = weighing.weightKg.kilograms
        }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "scale.weighing", content: content, trigger: nil))
    }
}

extension BathroomScale {
    private static var sample: [Weighing] {
        let imps: [Double] = [20, 300, 320, 310, 305, 18, 300, 315, 308, 302]
        return [(34, 83.1), (24, 82.6), (17, 82.2), (9, 81.7), (2, 81.4), (0, 81.2)].map { daysAgo, kg in
            Weighing(
                date: .now.addingTimeInterval(-Double(daysAgo) * 86_400 - 3600), weightKg: kg, impedances: imps,
                composition: Wla25.compute(heightCm: 178, weightKg: kg, impedances: imps, age: 32, male: true))
        }
    }
}

extension BathroomScale: CBCentralManagerDelegate {
    nonisolated func centralManager(_ central: CBCentralManager, willRestoreState state: [String: Any]) {
        let restored = (state[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral])?.first
        MainActor.assumeIsolated {
            if let restored {
                scale = restored
                restored.delegate = self
            }
        }
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            switch central.state {
            case .poweredOn: connect()
            case .unauthorized, .poweredOff, .unsupported: status = .noBluetooth
            default: break
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? "").lowercased()
        // Other scales use the same service; this protocol is only the Relaxmedic's.
        guard name.hasPrefix("relaxmedic") else { return }
        MainActor.assumeIsolated {
            central.stopScan()
            UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: Self.scaleKey)
            scale = peripheral
            connect()
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            link = RelaxmedicProtocol()
            lastResult = nil
            status = .measuring(kg: 0)
        }
        peripheral.discoverServices([CBUUID(string: RelaxmedicProtocol.service)])
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) {
        MainActor.assumeIsolated { connect() }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        MainActor.assumeIsolated { connect() }
    }
}

extension BathroomScale: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        for service in peripheral.services ?? [] where service.uuid == CBUUID(string: RelaxmedicProtocol.service) {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        for characteristic in service.characteristics ?? []
        where [RelaxmedicProtocol.live, RelaxmedicProtocol.result].map(CBUUID.init(string:)).contains(characteristic.uuid) {
            peripheral.setNotifyValue(true, for: characteristic)
        }
        MainActor.assumeIsolated {
            readNow()
            write(link.profile(
                now: .now, timeZone: .current, heightCm: ScaleProfile.heightCm, weightKg: weighings.last?.weightKg ?? 70,
                age: ScaleProfile.age ?? 30, male: ScaleProfile.male))
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard let value = characteristic.value else { return }
        MainActor.assumeIsolated {
            switch link.receive([UInt8](value)) {
            case .liveWeight(let kg):
                status = .measuring(kg: kg)
            case .result(let kg, let impedances, let ack):
                write(link.ack(ack))
                // The scale repeats the result until acknowledged.
                guard lastResult != kg else { return }
                lastResult = kg
                save(kg: kg, impedances: impedances)
            case .ackRequest(let ack):
                write(link.ack(ack))
            case nil:
                break
            }
        }
    }
}
