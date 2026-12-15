import CoreWLAN
import CoreLocation
import Foundation
import Network

/// One user-selected Pocket. The pairing ID is local to this installation.
/// The WPA passphrase stays in memory and is never part of a status event.
public final class PocketWiFi: NSObject, CLLocationManagerDelegate {
    public enum Event {
        case progress(String), ready, failed(String)
    }

    public let name: String
    private let event: (Event) -> Void
    private var send: ((Data) -> Void)?
    private var authorization: CLLocationManager?
    private var awaitingPassphrase: String?
    private var heartbeat: Timer?
    private var monitor: NWPathMonitor?
    private enum Phase { case discovering, pairing, credentials, joining, finished }
    private var phase = Phase.discovering
    private var approvalRequested = false
    private var nameChecked = false
    private var attempts = 0

    public init(name: String, event: @escaping (Event) -> Void) {
        self.name = name
        self.event = event
        super.init()
        // macOS can rejoin a saved network at any point during BLE discovery.
        let path = NWPathMonitor(requiredInterfaceType: .wifi)
        monitor = path
        path.pathUpdateHandler = { [weak self] _ in
            guard let self, self.phase != .finished, Self.onCameraSubnet else { return }
            self.cancel()
            self.event(.ready)
        }
        path.start(queue: .main)
        // Osmo Client BLE discovery window, exclusive of the approval prompt.
        DispatchQueue.main.asyncAfter(deadline: .now()+15) { [weak self] in
            guard let self, self.phase == .discovering else { return }
            self.fail("Pocket not found over Bluetooth. Check the camera name and close other DJI clients.")
        }
    }

    public func cancel() {
        phase = .finished
        authorization?.delegate = nil; authorization = nil; awaitingPassphrase = nil
        heartbeat?.invalidate(); heartbeat = nil
        monitor?.cancel(); monitor = nil
        send = nil
    }
    deinit { cancel() }

    private func fail(_ reason: String) {
        guard phase != .finished else { return }
        cancel()
        event(.failed(reason))
    }

    private func request(_ id: UInt16, _ group: UInt8, _ code: UInt8, _ destination: UInt8, _ bytes: [UInt8]) {
        send?(TelemetryDecoder.cameraPacket(sequence: id, command: code, payload: bytes, receiver: destination, group: group))
    }

    public func pair(identifier: UUID, send: @escaping (Data) -> Void) {
        guard phase == .discovering else { return }
        phase = .pairing
        self.send = send
        event(.progress("Pairing with the Pocket…"))
        let id = Array(identifier.uuidString.lowercased().replacingOccurrences(of: "-", with: "").utf8)
        request(0x802b, 0, 0x2b, 0xf0, [4,0])
        // Session wake delay and camera approval window from Osmo Client §3.3.
        DispatchQueue.main.asyncAfter(deadline: .now()+0.12) { [weak self] in
            guard let self, self.phase == .pairing else { return }
            let payload = [UInt8(id.count)] + id + [4] + Array("osmo".utf8)
            self.request(0x8092, 7, 0x45, 7, payload)
            // Osmo Client §3.3 retries unanswered pairing frames at 2.5 and 5 s.
            for delay in [2.5, 5.0] {
                DispatchQueue.main.asyncAfter(deadline: .now()+delay) { [weak self] in
                    guard let self, self.phase == .pairing, !self.approvalRequested else { return }
                    self.request(0x8092, 7, 0x45, 7, payload)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now()+20) { [weak self] in
                guard let self, self.phase == .pairing else { return }
                self.fail("Bluetooth approval timed out. Retry and confirm on the Pocket.")
            }
        }
    }

    private func paired() {
        guard phase == .pairing else { return }
        phase = .credentials
        event(.progress("Reading the paired Pocket’s Wi-Fi details…"))
        request(0x8053, 0x53, 0x10, 0x1c, [0,0,0,0])
        heartbeat = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.request(0x802b, 0, 0x2b, 0xf0, [1,1])
        }
        DispatchQueue.main.asyncAfter(deadline: .now()+0.8) { [weak self] in self?.readNetwork() }
    }

    private func readNetwork() {
        guard phase == .credentials else { return }
        // Osmo Client ble.py uses three credential windows of four seconds.
        guard attempts < 3 else { fail("Pocket did not return Wi-Fi details. Join manually or retry."); return }
        attempts += 1
        if nameChecked { request(0x800e, 7, 14, 7, []) }
        else { request(0x8007, 7, 7, 7, []) }
        DispatchQueue.main.asyncAfter(deadline: .now()+4) { [weak self] in self?.readNetwork() }
    }

    public func receive(_ data: Data) {
        for m in LinkMessage.parse(Array(data)) where m.group == 7 && m.source == 7 {
            let b = Array(m.payload)
            if phase == .pairing, m.code == 0x45, m.sequence == 0x8092, m.flags == 0xc0,
               b.count >= 2, b[0] == 0 {
                if b[1] == 1 { paired() }
                else if b[1] == 2 { approvalRequested = true; event(.progress("Approve OpenPocket on the Pocket touchscreen.")) }
                else { fail("The Pocket declined Bluetooth pairing.") }
            } else if phase == .pairing, m.code == 0x46, m.flags == 0x40 || m.flags == 0xc0 {
                if m.flags == 0x40 {
                    send?(TelemetryDecoder.cameraPacket(sequence: m.sequence, command: 0x46, payload: [0],
                                                         receiver: 7, group: 7, flags: 0xc0))
                }
                if b.first == 1 { paired() } else { fail("Pairing was not approved on the Pocket.") }
            } else if phase == .credentials, m.flags == 0xc0 {
                if m.code == 7, m.sequence == 0x8007 {
                    guard PocketLink.pocketName(m.payload) == name else {
                        fail("Bluetooth and Wi-Fi names differ. Select the matching camera."); return
                    }
                    nameChecked = true
                    request(0x800e, 7, 14, 7, [])
                } else if m.code == 14, m.sequence == 0x800e, nameChecked,
                          b.count > 2, b[0] == 0, Int(b[1]) == b.count-2,
                          let secret = String(bytes: b.dropFirst(2), encoding: .utf8) {
                    join(secret)
                }
            }
        }
    }

    /// Check only the Mac's Wi-Fi adapter, never a similarly numbered Ethernet or VPN route.
    public static var onCameraSubnet: Bool {
        guard let device = CWWiFiClient.shared().interface()?.interfaceName else { return false }
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0 else { return false }
        defer { freeifaddrs(interfaces) }
        var item = interfaces
        while let entry = item?.pointee {
            defer { item = entry.ifa_next }
            guard String(cString: entry.ifa_name) == device, let address = entry.ifa_addr,
                  address.pointee.sa_family == AF_INET else { continue }
            let ip = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
            if UInt32(bigEndian: ip) >> 8 == 0xc0a802 { return true }
        }
        return false
    }

    private func join(_ secret: String) {
        phase = .joining
        // The CoreWLAN SDK documents redaction without Location Services.
        // Ask for network identity access only. Never request coordinates.
        let manager = CLLocationManager()
        authorization = manager
        awaitingPassphrase = secret
        manager.delegate = self
        if manager.authorizationStatus == .notDetermined {
            event(.progress("Allow Location access for Wi-Fi names, or join manually in macOS."))
            manager.requestWhenInUseAuthorization()
        } else { locationManagerDidChangeAuthorization(manager) }
    }

    public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard phase == .joining, manager === authorization,
              manager.authorizationStatus != .notDetermined, let secret = awaitingPassphrase else { return }
        awaitingPassphrase = nil
        guard manager.authorizationStatus == .authorizedAlways else {
            fail("Wi-Fi names unavailable. Join the Pocket in the macOS Wi-Fi menu and use Connect Wi-Fi control.")
            return
        }
        event(.progress("Joining the Pocket network…"))
        let ssid = Data(name.utf8)
        Task { @MainActor [weak self] in
            do {
                // Scans can complete before the AP starts broadcasting.
                // In the wake test the first scans missed it, then the next
                // directed scan found it within one DJI connection window.
                let end = Date().addingTimeInterval(PocketLink.connectionWindow)
                func findNetwork() async throws -> CWNetwork? {
                    try await Task.detached {
                        guard let wifi = CWWiFiClient.shared().interface() else { throw PocketError("Turn on Wi-Fi.") }
                        let matches = try wifi.scanForNetworks(withSSID: ssid).filter {
                            $0.ssidData == ssid && $0.supportsSecurity(.wpa2Personal)
                        }
                        guard matches.count <= 1 else {
                            throw PocketError("Expected one matching WPA2 Pocket network, found \(matches.count). Join manually and reconnect.")
                        }
                        return matches.first
                    }.value
                }
                var found = try await findNetwork()
                if found == nil, self?.phase == .joining {
                    self?.event(.progress("Waiting for the Pocket to broadcast Wi-Fi…"))
                    let remaining = end.timeIntervalSinceNow
                    if remaining > 0 { try await Task.sleep(for: .seconds(remaining)) }
                    guard self?.phase == .joining else { return }
                    found = try await findNetwork()
                }
                guard let network = found else {
                    throw PocketError("No matching WPA2 network after wake. Check the Pocket’s wireless settings or join manually.")
                }
                guard self?.phase == .joining else { return }
                // macOS may auto-join a saved Pocket during the directed scan.
                if Self.onCameraSubnet { self?.waitForAddress(); return }
                try await Task.detached {
                    guard let wifi = CWWiFiClient.shared().interface() else { throw PocketError("Turn on Wi-Fi.") }
                    try wifi.associate(to: network, password: secret)
                }.value
                self?.waitForAddress()
            } catch {
                // -3900 was followed by a valid address on the saved network
                // during testing. The UDP identity check is still mandatory.
                if (error as NSError).code == -3900 {
                    self?.waitForAddress()
                    return
                }
                self?.fail((error as? PocketError)?.localizedDescription ??
                    "macOS could not join the Pocket (code \((error as NSError).code)). Join in the Wi-Fi menu and reconnect.")
            }
        }
    }

    private func waitForAddress() {
        guard phase == .joining else { return }
        if Self.onCameraSubnet { cancel(); event(.ready); return }
        event(.progress("Waiting for the Pocket Wi-Fi address…"))
        // Allow one complete DJI connection window for DHCP after association.
        DispatchQueue.main.asyncAfter(deadline: .now()+PocketLink.connectionWindow) { [weak self] in
            guard let self, self.phase == .joining else { return }
            self.fail("No Pocket Wi-Fi address. Check the network and reconnect.")
        }
    }
}
