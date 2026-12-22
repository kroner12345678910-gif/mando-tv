import Foundation
import Network

enum WakeOnLAN {
    static func wake(macAddress: String) throws {
        let cleaned = macAddress.replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
        guard cleaned.count == 12,
              let mac = UInt64(cleaned, radix: 16) else {
            throw RemoteError.message("Para encender la LG añade su dirección MAC en el dispositivo.")
        }
        var packet = Data(repeating: 0xff, count: 6)
        let macBytes = (0..<6).map { UInt8((mac >> UInt64(40 - $0 * 8)) & 0xff) }
        for _ in 0..<16 { packet.append(contentsOf: macBytes) }

        for host in ["255.255.255.255"] {
            let connection = NWConnection(
                host: NWEndpoint.Host(host),
                port: NWEndpoint.Port(rawValue: 9)!,
                using: .udp)
            connection.start(queue: .global())
            connection.send(content: packet, completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
    }
}
