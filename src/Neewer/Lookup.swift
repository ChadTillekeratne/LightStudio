import Foundation

extension Controller {
    nonisolated static func lookup(_ name: String) -> [UInt8] {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        process.standardOutput = pipe
        guard (try? process.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let rows = json["SPBluetoothDataType"] as? [[String: Any]]
        else { return [] }
        var matches = [[UInt8]]()
        for row in rows {
            for item in row["device_connected"] as? [[String: Any]] ?? [] {
                if let details = item[name] as? [String: Any],
                    let value = details["device_address"] as? String
                {
                    matches.append(value.split(separator: ":").compactMap { UInt8($0, radix: 16) })
                }
            }
        }
        return matches.count == 1 ? matches[0] : []
    }
}
