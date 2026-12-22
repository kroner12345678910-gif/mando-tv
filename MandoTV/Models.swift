import Foundation

enum TVKind: String, Codable, CaseIterable, Identifiable {
    case lg = "LG webOS"
    case fireTV = "Fire TV"
    var id: String { rawValue }
    var icon: String { self == .lg ? "tv" : "flame.fill" }
}

struct TVDevice: Identifiable, Codable, Equatable, Hashable {
    var id = UUID()
    var name: String
    var kind: TVKind
    var ipAddress: String
    var macAddress: String = ""
}

enum RemoteButton: String, CaseIterable {
    case power, home, back, menu, info, exit
    case up, down, left, right, ok
    case volumeUp, volumeDown, mute
    case channelUp, channelDown
    case playPause, play, pause, stop, rewind, fastForward
    case inputHDMI1, inputHDMI2, inputHDMI3, inputHDMI4
    case netflix, primeVideo, youtube, disneyPlus, plex
}

enum ConnectionState: Equatable {
    case disconnected
    case connecting
    case waitingForTV(String)
    case connected
    case failed(String)

    var text: String {
        switch self {
        case .disconnected: return "Sin conectar"
        case .connecting: return "Conectando…"
        case .waitingForTV(let message): return message
        case .connected: return "Conectado"
        case .failed(let message): return message
        }
    }
    var isConnected: Bool { self == .connected }
}

enum RemoteError: LocalizedError {
    case invalidAddress
    case notConnected
    case timeout
    case message(String)
    var errorDescription: String? {
        switch self {
        case .invalidAddress: return "Revisa la dirección IP."
        case .notConnected: return "Primero conecta con el dispositivo."
        case .timeout: return "El dispositivo no responde. Comprueba que esté encendido y en la misma wifi."
        case .message(let text): return text
        }
    }
}
