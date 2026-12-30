// SPDX-License-Identifier: GPL-3.0-or-later
// CoreBluetooth counterpart of PodLink.kt.
import Combine
import CoreBluetooth
import Foundation

/// Owns the Bluetooth link: writes frames to the Pod and hosts the mirror service it replies through.
/// Everything runs on the main queue.
final class PodLink: NSObject, ObservableObject {
    enum State: String {
        case off = "Bluetooth is off"
        case denied = "Bluetooth permission needed"
        case idle = "Not connected"
        case searching = "Looking for the Pod…"
        case connecting = "Connecting…"
        case connected = "Connected"
    }

    @Published private(set) var state = State.idle
    @Published private(set) var awaitingPin = false
    @Published private(set) var pinRejected = false
    @Published private(set) var log: [String] = []

    /// Called once the Pod is paired and ready for the clock.
    var onReady: (() -> Void)?
    /// Called when a Pod is paired, or with nil when it is forgotten.
    var onPodChanged: ((UUID?) -> Void)?

    private let serviceID = CBUUID(string: PodProtocol.serviceUUID)
    private let characteristicID = CBUUID(string: PodProtocol.characteristicUUID)
    private let savedKey = "pairedPod"

    private var central: CBCentralManager!
    private var server: CBPeripheralManager!
    private var pod: CBPeripheral?
    private var characteristic: CBCharacteristic?
    private var queue: [[UInt8]] = []
    private var wanted = false

    private(set) var savedID: UUID? {
        get { UserDefaults.standard.string(forKey: savedKey).flatMap(UUID.init(uuidString:)) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: savedKey) }
    }

    var isPaired: Bool { savedID != nil }

    /// Starts Bluetooth. Asks for permission the first time.
    func connect() {
        wanted = true
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
            server = CBPeripheralManager(delegate: self, queue: .main)
        } else {
            open()
        }
    }

    func disconnect() {
        wanted = false
        guard let central, central.state == .poweredOn else { return }
        central.stopScan()
        if let pod { central.cancelPeripheralConnection(pod) }
        dropped()
    }

    func forget() {
        savedID = nil
        onPodChanged?(nil)
        disconnect()
    }

    /// Switches to another bike's Pod, or looks for a new one if `id` is nil.
    func use(pod id: UUID?) {
        guard id != savedID || id == nil else { return }
        let reconnect = wanted
        disconnect()
        savedID = id
        if reconnect { connect() }
    }

    func submit(pin: String) {
        guard let frame = PodProtocol.pin(pin) else { return }
        pinRejected = false
        send(frame)
    }

    /// Used when the Pod accepted the PIN but its reply never reached the phone.
    func confirmPairedManually() {
        note("Pairing confirmed by hand")
        paired()
    }

    func send(_ frame: [UInt8]) {
        guard state == .connected else { return }
        // Frames repeat every second, so when the link stalls only recent ones matter.
        if queue.count >= 4 { queue.removeFirst() }
        queue.append(frame)
        drain()
    }

    private func open() {
        guard wanted, let central, central.state == .poweredOn, pod == nil else { return }
        if let id = savedID, let known = central.retrievePeripherals(withIdentifiers: [id]).first {
            // iOS keeps this request pending, so it connects whenever the ignition comes on.
            start(known)
        } else {
            state = .searching
            central.scanForPeripherals(withServices: [serviceID])
        }
    }

    private func start(_ p: CBPeripheral) {
        central.stopScan()
        pod = p
        p.delegate = self
        state = .connecting
        central.connect(p)
    }

    private func ready() {
        guard state != .connected else { return }
        state = .connected
        if isPaired {
            send(PodProtocol.resume)
            // The Pod needs about 200 ms after the resume handshake before it takes the clock.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.onReady?() }
        } else {
            awaitingPin = true
            send(PodProtocol.pairNew)
        }
    }

    private func paired() {
        savedID = pod?.identifier
        onPodChanged?(savedID)
        awaitingPin = false
        pinRejected = false
        onReady?()
    }

    private func dropped() {
        pod = nil
        characteristic = nil
        queue = []
        awaitingPin = false
        pinRejected = false
        if state != .off, state != .denied { state = .idle }
    }

    private func drain() {
        guard let pod, let characteristic else { return }
        while !queue.isEmpty, pod.canSendWriteWithoutResponse {
            pod.writeValue(Data(queue.removeFirst()), for: characteristic, type: .withoutResponse)
        }
    }

    private func received(_ data: Data, via route: String) {
        let bytes = [UInt8](data)
        note("Pod (\(route)): " + bytes.map { String(format: "%02X", $0) }.joined(separator: " "))
        guard awaitingPin, let accepted = PodProtocol.pinReply(bytes) else { return }
        if accepted { paired() } else { pinRejected = true }
    }

    private func note(_ line: String) {
        log.insert(line, at: 0)
        if log.count > 30 { log.removeLast() }
    }
}

extension PodLink: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        switch c.state {
        case .poweredOn:
            if state == .off || state == .denied { state = .idle }
            open()
        case .unauthorized:
            state = .denied
            dropped()
        default:
            state = .off
            dropped()
        }
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData: [String: Any], rssi: NSNumber) {
        guard pod == nil else { return }
        note("Found \(p.name ?? "Pod")")
        start(p)
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        guard p === pod else { return }
        p.discoverServices([serviceID])
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        retry(p, error)
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        retry(p, error)
    }

    private func retry(_ p: CBPeripheral, _ error: Error?) {
        guard p === pod else { return }
        note("Disconnected" + (error.map { ": \($0.localizedDescription)" } ?? ""))
        dropped()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.open() }
    }
}

extension PodLink: CBPeripheralDelegate {
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard p === pod else { return }
        guard let service = p.services?.first(where: { $0.uuid == serviceID }) else {
            note("Pod service missing")
            central.cancelPeripheralConnection(p)
            return
        }
        p.discoverCharacteristics([characteristicID], for: service)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard p === pod else { return }
        guard let c = service.characteristics?.first(where: { $0.uuid == characteristicID }) else {
            note("Pod characteristic missing")
            central.cancelPeripheralConnection(p)
            return
        }
        characteristic = c
        if c.properties.contains(.notify) || c.properties.contains(.indicate) {
            p.setNotifyValue(true, for: c)
        } else {
            ready()
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        if p === pod { ready() }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        if p === pod, let data = c.value { received(data, via: "notify") }
    }

    func peripheralIsReady(toSendWriteWithoutResponse p: CBPeripheral) {
        if p === pod { drain() }
    }
}

/// The Pod answers by writing to a matching service hosted on the phone.
extension PodLink: CBPeripheralManagerDelegate {
    func peripheralManagerDidUpdateState(_ m: CBPeripheralManager) {
        guard m.state == .poweredOn else { return }
        m.removeAllServices()
        let service = CBMutableService(type: serviceID, primary: true)
        service.characteristics = [CBMutableCharacteristic(
            type: characteristicID, properties: [.read, .write, .writeWithoutResponse],
            value: nil, permissions: [.readable, .writeable])]
        m.add(service)
    }

    func peripheralManager(_ m: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error { note("Reply service failed: \(error.localizedDescription)") }
    }

    func peripheralManager(_ m: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        for r in requests { if let data = r.value { received(data, via: "write") } }
        if let first = requests.first { m.respond(to: first, withResult: .success) }
    }

    func peripheralManager(_ m: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        request.value = Data()
        m.respond(to: request, withResult: .success)
    }
}
