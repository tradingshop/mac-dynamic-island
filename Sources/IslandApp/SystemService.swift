import Foundation
import IOKit.ps
import Network

struct SystemSnapshot {
    var battery: Int?
    var charging = false
    var memoryGB: Int = 0
    var diskFreeGB: Int64 = 0
    var load = 0.0
    var network = "Нет сети"
}

final class SystemService {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "island.network")
    private(set) var network = "Нет сети"
    var onNetworkChange: (() -> Void)?

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let label: String
            if path.status != .satisfied { label = "Нет сети" }
            else if path.usesInterfaceType(.wifi) { label = "Wi-Fi" }
            else if path.usesInterfaceType(.wiredEthernet) { label = "Ethernet" }
            else if path.usesInterfaceType(.cellular) { label = "Сотовая сеть" }
            else { label = "Сеть подключена" }
            DispatchQueue.main.async {
                self?.network = label
                self?.onNetworkChange?()
            }
        }
        monitor.start(queue: queue)
    }

    deinit { monitor.cancel() }

    func snapshot() -> SystemSnapshot {
        var result = SystemSnapshot()
        result.network = network
        result.memoryGB = Int(ProcessInfo.processInfo.physicalMemory / 1_073_741_824)
        let root = URL(fileURLWithPath: "/")
        if let values = try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let free = values.volumeAvailableCapacityForImportantUsage {
            result.diskFreeGB = free / 1_000_000_000
        }
        var loads = [Double](repeating: 0, count: 3)
        if getloadavg(&loads, 3) > 0 { result.load = loads[0] }
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for source in list {
                guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                      let capacity = description[kIOPSCurrentCapacityKey] as? Int,
                      let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
                result.battery = Int(Double(capacity) / Double(maximum) * 100)
                result.charging = description[kIOPSIsChargingKey] as? Bool ?? false
                break
            }
        }
        return result
    }
}
