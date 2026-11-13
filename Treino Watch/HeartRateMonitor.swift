import CoreBluetooth
import Observation

/// Frequência cardíaca por Bluetooth, no perfil padrão (cinta de peito ou relógio em modo "transmitir FC":
/// Coros, Garmin e parte dos Amazfit e Huawei fazem isso). Só liga quando a pessoa pede, na tela de gravação.
@MainActor
@Observable
final class HeartRateMonitor: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let enabledKey = "gravacaoSensorFC"
    private static let service = CBUUID(string: "180D")
    private static let measurement = CBUUID(string: "2A37")

    private(set) var bpm: Int?
    private(set) var deviceName: String?
    /// Bluetooth desligado ou sem permissão.
    private(set) var unavailable = false

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var peripheral: CBPeripheral?
    @ObservationIgnored private var lastValue = Date.distantPast

    var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: Self.enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.enabledKey) }
    }

    /// Leitura dos últimos 10 s; nil quando o sensor parou de mandar.
    var currentBPM: Int? {
        Date().timeIntervalSince(lastValue) <= 10 ? bpm : nil
    }

    func start() {
        guard enabled, central == nil else { return }
        central = CBCentralManager(delegate: self, queue: nil)
    }

    func stop() {
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        central?.stopScan()
        central = nil
        peripheral = nil
        bpm = nil
        deviceName = nil
        unavailable = false
    }

    private func search() {
        guard let central, central.state == .poweredOn, peripheral == nil else { return }
        // Um relógio já pareado com o iPhone não aparece na busca: vem por aqui.
        if let known = central.retrieveConnectedPeripherals(withServices: [Self.service]).first {
            connect(known)
        } else {
            central.scanForPeripherals(withServices: [Self.service])
        }
    }

    private func connect(_ found: CBPeripheral) {
        central?.stopScan()
        peripheral = found
        found.delegate = self
        central?.connect(found)
    }

    private func lost() {
        peripheral = nil
        bpm = nil
        deviceName = nil
        search()
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            unavailable = central.state == .poweredOff || central.state == .unauthorized || central.state == .unsupported
            search()
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        MainActor.assumeIsolated {
            guard self.peripheral == nil else { return }
            connect(peripheral)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            deviceName = peripheral.name
            peripheral.discoverServices([Self.service])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { lost() }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { lost() }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            for service in peripheral.services ?? [] where service.uuid == Self.service {
                peripheral.discoverCharacteristics([Self.measurement], for: service)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            for characteristic in service.characteristics ?? [] where characteristic.uuid == Self.measurement {
                peripheral.setNotifyValue(true, for: characteristic)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard characteristic.uuid == Self.measurement, let data = characteristic.value,
                  let value = HeartRateParser.bpm(from: [UInt8](data)) else { return }
            bpm = value
            lastValue = Date()
        }
    }
}
