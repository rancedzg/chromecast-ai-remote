import Foundation
import CoreBluetooth

/// Connects concurrently to Chromecast Remote's ATVV BLE service (AB5E0001-...)
/// to detect the black Google Assistant / Voice button press.
final class ATVVVoiceMonitor: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    var onVoiceButtonPressed: (() -> Void)?
    var onStatusChange: ((String) -> Void)?

    private let atvvServiceUUID = CBUUID(string: "AB5E0001-5A21-4F05-BC7D-AF01F617B664")
    private let txCharUUID      = CBUUID(string: "AB5E0002-5A21-4F05-BC7D-AF01F617B664")
    private let rxCharUUID      = CBUUID(string: "AB5E0003-5A21-4F05-BC7D-AF01F617B664")
    private let ctlCharUUID     = CBUUID(string: "AB5E0004-5A21-4F05-BC7D-AF01F617B664")

    private var centralManager: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var txChar: CBCharacteristic?
    private var reconnectTimer: Timer?
    private var lastVoiceTrigger: Date = .distantPast

    func start() {
        centralManager = CBCentralManager(delegate: self, queue: .main)
    }

    func stop() {
        reconnectTimer?.invalidate()
        reconnectTimer = nil
        if let p = peripheral {
            centralManager?.cancelPeripheralConnection(p)
        }
        peripheral = nil
        centralManager = nil
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            onStatusChange?("蓝牙就绪，正在连接语音通道...")
            connectToRemote()
            reconnectTimer?.invalidate()
            reconnectTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
                self?.ensureConnected()
            }
        case .unauthorized:
            onStatusChange?("蓝牙未授权（语音键需蓝牙权限）")
        case .poweredOff:
            onStatusChange?("蓝牙已关闭")
        default:
            break
        }
    }

    func ensureConnected() {
        guard let cm = centralManager, cm.state == .poweredOn else { return }
        if let p = peripheral, p.state == .connected || p.state == .connecting {
            return
        }
        connectToRemote()
    }

    private func connectToRemote() {
        guard let cm = centralManager, cm.state == .poweredOn else { return }
        let connected = cm.retrieveConnectedPeripherals(withServices: [atvvServiceUUID])
        if let remote = connected.first {
            self.peripheral = remote
            remote.delegate = self
            cm.connect(remote, options: nil)
        } else {
            onStatusChange?("等待 Chromecast 遥控器唤醒...")
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        onStatusChange?("ATVV 语音键已连接")
        peripheral.discoverServices([atvvServiceUUID])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        onStatusChange?("ATVV 已休眠（按键自动重连）")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.ensureConnected()
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services else { return }
        for service in services where service.uuid == atvvServiceUUID {
            peripheral.discoverCharacteristics([txCharUUID, rxCharUUID, ctlCharUUID], for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let chars = service.characteristics else { return }
        for char in chars {
            if char.uuid == txCharUUID {
                txChar = char
            } else if char.uuid == ctlCharUUID || char.uuid == rxCharUUID {
                peripheral.setNotifyValue(true, for: char)
            }
        }
        // Send ATVV v1.0 GET_CAPS via .withoutResponse (AB5E0002 only supports writeWithoutResponse)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self = self, let tx = self.txChar else { return }
            let getCaps = Data([0x0A, 0x01, 0x00, 0x00, 0x03])
            peripheral.writeValue(getCaps, for: tx, type: .withoutResponse)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == ctlCharUUID,
              let data = characteristic.value,
              let opcode = data.first else {
            return
        }
        if opcode == 0x0B {
            onStatusChange?("ATVV 语音键已就绪 (v1.0)")
            return
        }
        // ATVV Control opcodes:
        // 0x08 = START_SEARCH (black Google Assistant button pressed!)
        // 0x04 = AUDIO_START / MIC_OPEN
        if opcode == 0x08 || opcode == 0x04 {
            let now = Date()
            // Debounce within 2.0s so holding the black button strictly fires once
            if now.timeIntervalSince(lastVoiceTrigger) > 2.0 {
                lastVoiceTrigger = now
                onVoiceButtonPressed?()
            }
        }
    }
}
