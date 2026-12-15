import Foundation
import CoreBluetooth

// Run only with the exact advertised name of the operator's camera.
// Subscribe for status. --query additionally requests tracking status once.
// --interactive enables explicit selection/clear requests. No pairing,
// network changes or recording commands. Never infer success from a write.
@main final class TrackingProbe: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private var central: CBCentralManager!
    private var body: CBPeripheral?
    private var decoder = [CBUUID: TelemetryDecoder]()
    private var seen = Set<UUID>()
    private var requested = false
    private var writer: CBCharacteristic?
    private var sequence: UInt16 = 0
    private var interactive: Bool { CommandLine.arguments.last == "--interactive" }
    private var counts = [String: Int]()
    private let fff5 = CBUUID(string: "FFF5")
    static func main() {
        let options = Array(CommandLine.arguments.dropFirst(2))
        guard CommandLine.arguments.count >= 2, options.isEmpty || options == ["--query"] || options == ["--interactive"] else {
            print("Pass the exact Pocket 3 Bluetooth name and optionally --query or --interactive.")
            exit(1)
        }
        let probe = TrackingProbe()
        probe.central = CBCentralManager(delegate: probe, queue: .main)
        if probe.interactive {
            print("Keep the gimbal clear. Commands: status, center, stop, counts, quit. Quitting cannot stop the camera.")
            DispatchQueue.global().async {
                while let line = readLine() { DispatchQueue.main.async { probe.command(line) } }
                DispatchQueue.main.async { probe.command("quit") }
            }
            RunLoop.main.run()
            return
        }
        // Same 20-second observation window as the other hardware probes.
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 20))
        if let camera = probe.body { probe.central.cancelPeripheralConnection(camera) }
        print("Bluetooth authorization", CBManager.authorization.rawValue, "state", probe.central.state.rawValue,
              "advertisers", probe.seen.count, "selected", probe.body != nil, "query sent", probe.requested)
        print("Decoded notifications", probe.counts)
    }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else { print("Bluetooth state",central.state.rawValue); return }
        let existing = central.retrieveConnectedPeripherals(withServices: [CBUUID(string: "FFF0")])
            .filter { $0.name == CommandLine.arguments[1] }
        if existing.count == 1, let p = existing.first, p.name?.lowercased().contains("pocket3") == true {
            body = p; p.delegate = self; central.connect(p)
        } else { central.scanForPeripherals(withServices: nil) }
    }
    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String:Any], rssi: NSNumber) {
        seen.insert(p.identifier)
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? p.name
        guard let name, name.caseInsensitiveCompare(CommandLine.arguments[1]) == .orderedSame,
              name.lowercased().contains("pocket3"), body == nil else { return }
        body = p; central.stopScan(); p.delegate = self; central.connect(p)
    }
    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        p.discoverServices([CBUUID(string: "FFF0")])
    }
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = p.services?.first else { return }
        p.discoverCharacteristics([CBUUID(string: "FFF4"),fff5], for: service)
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        for c in s.characteristics ?? [] where c.properties.contains(.notify) || c.properties.contains(.indicate) {
            p.setNotifyValue(true, for: c)
        }
    }
    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        print(c.uuid.uuidString, "subscribed",c.isNotifying)
        guard c.uuid == fff5 else { return }
        writer = c.isNotifying && c.properties.contains(.writeWithoutResponse) ? c : nil
        if CommandLine.arguments.last == "--query", !requested { command("status") }
    }

    private func command(_ line: String) {
        if line == "quit" {
            if let body { central.cancelPeripheralConnection(body) }
            print("Decoded notifications", counts)
            exit(0)
        }
        if line == "counts" { print(counts); return }
        guard let body, body.state == .connected, let writer, writer.isNotifying, body.canSendWriteWithoutResponse else {
            print("Wait for FFF5 notifications or reconnect."); return
        }
        sequence = sequence == .max ? 1 : sequence + 1
        do {
            let packet: Data
            switch line {
            case "status":
                packet = TelemetryDecoder.trackingStatus(sequence: sequence)
            case "center" where interactive:
                // Face box previously confirmed aligned at 141 × 166 pt on a 785 pt wide UHD preview.
                let width = 141.0 / 785, height = 166.0 / (785 * 9 / 16)
                let target = CGRect(x: (1-width)/2, y: (1-height)/2, width: width, height: height)
                packet = try TelemetryDecoder.trackingSelection(target, sequence: sequence)
            case "stop" where interactive:
                packet = try TelemetryDecoder.trackingSelection(nil, sequence: sequence)
            default:
                print("Choose status, center, stop, counts or quit."); return
            }
            let maximum = body.maximumWriteValueLength(for: .withoutResponse)
            guard packet.count <= maximum else {
                print("BLE write limit \(maximum) bytes, requested \(packet.count). Reconnect with a larger MTU.")
                return
            }
            counts = [:]
            body.writeValue(packet, for: writer, type: .withoutResponse)
            requested = true
            print("Requested \(line), sequence \(sequence). Check counts and the Pocket screen for actual state.")
        } catch { print(error.localizedDescription) }
    }
    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard let data = c.value else { return }
        for item in decoder[c.uuid,default:TelemetryDecoder()].receive(data) {
            let category: String
            switch item {
            case .tracking(.locked(let box)): category = box == nil ? "locked without bounds" : "target box"
            case .tracking(.idle): category = "idle"
            case .battery: category = "battery"
            case .storage: category = "storage"
            case .transition, .recording: category = "recording status"
            case .exposure: category = "exposure"
            }
            if interactive, case .tracking = item, counts[category] == nil { print("DJI report:", category) }
            counts[category,default:0] += 1
        }
    }
}
