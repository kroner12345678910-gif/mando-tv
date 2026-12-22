import Foundation
import Network
import Security

/// Cliente ADB mínimo para Fire TV por wifi (puerto 5555).
/// Requiere activar «Depuración ADB» en el Fire TV y aceptar la clave la primera vez.
final class FireTVADBClient {
    var onStateChange: ((ConnectionState) -> Void)?

    private let queue = DispatchQueue(label: "com.miguel.mandotv.adb")
    private let lock = NSLock()
    private var connection: NWConnection?
    private var buffer = Data()
    private var connected = false
    private var triedSignature = false
    private var sentPublicKey = false
    private var nextLocalID: UInt32 = 1
    private var connectContinuation: CheckedContinuation<Void, Error>?
    private var commandContinuations: [UInt32: CheckedContinuation<Void, Error>] = [:]

    private enum Command: UInt32 {
        case cnxn = 0x4e58_4e43 // CNXN
        case auth = 0x4854_5541 // AUTH
        case open = 0x4e45_504f // OPEN
        case okay = 0x5941_4b4f // OKAY
        case clse = 0x4553_4c43 // CLSE
        case wrte = 0x4554_5257 // WRTE
    }

    func connect(to device: TVDevice) async throws {
        disconnect()
        emit(.connecting)
        triedSignature = false
        sentPublicKey = false
        buffer.removeAll()

        guard let port = NWEndpoint.Port(rawValue: 5555) else { throw RemoteError.invalidAddress }
        let newConnection = NWConnection(host: NWEndpoint.Host(device.ipAddress), port: port, using: .tcp)
        connection = newConnection

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            lock.lock(); connectContinuation = continuation; lock.unlock()

            newConnection.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.receiveLoop()
                    self.sendMessage(.cnxn, arg0: 0x0100_0001, arg1: 256 * 1024,
                                     payload: Data("host::features=shell_v2,cmd\0".utf8))
                case .failed(let error):
                    self.finishConnect(.failure(error))
                    if self.connected { self.emit(.failed("Se perdió la conexión con Fire TV.")) }
                    self.connected = false
                case .cancelled:
                    self.connected = false
                default:
                    break
                }
            }
            newConnection.start(queue: queue)

            DispatchQueue.global().asyncAfter(deadline: .now() + 90) { [weak self] in
                guard let self, !self.connected else { return }
                self.finishConnect(.failure(RemoteError.timeout))
                self.disconnect()
            }
        }
        emit(.connected)
    }

    func disconnect() {
        connection?.cancel()
        connection = nil
        connected = false
        finishConnect(.failure(RemoteError.message("Conexión cerrada.")))
        lock.lock()
        let pending = commandContinuations
        commandContinuations.removeAll()
        lock.unlock()
        pending.values.forEach { $0.resume(throwing: RemoteError.message("Conexión cerrada.")) }
    }

    func send(_ button: RemoteButton) async throws {
        let command: String
        switch button {
        case .power: command = "input keyevent 26"
        case .home: command = "input keyevent 3"
        case .back: command = "input keyevent 4"
        case .menu: command = "input keyevent 82"
        case .info: command = "input keyevent 165"
        case .exit: command = "input keyevent 4"
        case .up: command = "input keyevent 19"
        case .down: command = "input keyevent 20"
        case .left: command = "input keyevent 21"
        case .right: command = "input keyevent 22"
        case .ok: command = "input keyevent 23"
        case .volumeUp: command = "input keyevent 24"
        case .volumeDown: command = "input keyevent 25"
        case .mute: command = "input keyevent 164"
        case .channelUp: command = "input keyevent 166"
        case .channelDown: command = "input keyevent 167"
        case .playPause: command = "input keyevent 85"
        case .play: command = "input keyevent 126"
        case .pause: command = "input keyevent 127"
        case .stop: command = "input keyevent 86"
        case .rewind: command = "input keyevent 89"
        case .fastForward: command = "input keyevent 90"
        case .inputHDMI1: command = "input keyevent 243"
        case .inputHDMI2: command = "input keyevent 244"
        case .inputHDMI3: command = "input keyevent 245"
        case .inputHDMI4: command = "input keyevent 246"
        case .netflix: command = launchCommand("com.netflix.ninja")
        case .primeVideo: command = launchCommand("com.amazon.avod")
        case .youtube: command = launchCommand("com.amazon.firetv.youtube")
        case .disneyPlus: command = launchCommand("com.disney.disneyplus")
        case .plex: command = launchCommand("com.plexapp.android")
        }
        try await sendShell(command)
    }

    func sendText(_ text: String) async throws {
        let cleaned = text
            .replacingOccurrences(of: " ", with: "%s")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: ";", with: "")
            .replacingOccurrences(of: "&", with: "")
            .replacingOccurrences(of: "|", with: "")
        guard !cleaned.isEmpty else { return }
        try await sendShell("input text \(cleaned)")
    }

    private func launchCommand(_ package: String) -> String {
        "monkey -p \(package) -c android.intent.category.LAUNCHER 1"
    }

    private func sendShell(_ shellCommand: String) async throws {
        guard connected, connection != nil else { throw RemoteError.notConnected }
        lock.lock()
        let localID = nextLocalID
        nextLocalID += 1
        lock.unlock()

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            lock.lock(); commandContinuations[localID] = continuation; lock.unlock()
            sendMessage(.open, arg0: localID, arg1: 0,
                        payload: Data("shell:\(shellCommand)\0".utf8))
            DispatchQueue.global().asyncAfter(deadline: .now() + 10) { [weak self] in
                self?.finishCommand(localID, .failure(RemoteError.timeout))
            }
        }
    }

    // MARK: - Protocolo ADB

    private func receiveLoop() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                self.buffer.append(data)
                self.parseBuffer()
            }
            if let error {
                if self.connected { self.emit(.failed("Se perdió la conexión con Fire TV.")) }
                self.connected = false
                self.finishConnect(.failure(error))
                return
            }
            if isComplete {
                self.connected = false
                return
            }
            self.receiveLoop()
        }
    }

    private func parseBuffer() {
        while buffer.count >= 24 {
            let header = [UInt8](buffer.prefix(24))
            func field(_ offset: Int) -> UInt32 {
                UInt32(header[offset]) |
                (UInt32(header[offset + 1]) << 8) |
                (UInt32(header[offset + 2]) << 16) |
                (UInt32(header[offset + 3]) << 24)
            }
            let commandRaw = field(0)
            let arg0 = field(4)
            let arg1 = field(8)
            let length = Int(field(12))
            guard buffer.count >= 24 + length else { return }
            let payload = Data(buffer.dropFirst(24).prefix(length))
            buffer.removeFirst(24 + length)
            guard let command = Command(rawValue: commandRaw) else { continue }
            handle(command, arg0: arg0, arg1: arg1, payload: payload)
        }
    }

    private func handle(_ command: Command, arg0: UInt32, arg1: UInt32, payload: Data) {
        switch command {
        case .cnxn:
            connected = true
            finishConnect(.success(()))
        case .auth:
            // arg0 = 1: el Fire TV envía un token para firmar.
            if !triedSignature {
                triedSignature = true
                do {
                    let signature = try sign(token: payload)
                    sendMessage(.auth, arg0: 2, arg1: 0, payload: signature)
                } catch {
                    finishConnect(.failure(error))
                }
            } else if !sentPublicKey {
                sentPublicKey = true
                emit(.waitingForTV("Acepta en el Fire TV el aviso «Permitir depuración USB» y marca «Permitir siempre»."))
                do {
                    sendMessage(.auth, arg0: 3, arg1: 0, payload: try androidPublicKeyData())
                } catch {
                    finishConnect(.failure(error))
                }
            } else {
                finishConnect(.failure(RemoteError.message("Fire TV rechazó la clave de la app.")))
            }
        case .wrte:
            // arg0 = id remoto, arg1 = id local.
            sendMessage(.okay, arg0: arg1, arg1: arg0, payload: Data())
        case .clse:
            finishCommand(arg1, .success(()))
        case .open, .okay:
            break
        }
    }

    private func sendMessage(_ command: Command, arg0: UInt32, arg1: UInt32, payload: Data) {
        var data = Data()
        let checksum = payload.reduce(UInt32(0)) { $0 &+ UInt32($1) }
        for value in [command.rawValue, arg0, arg1, UInt32(payload.count), checksum, command.rawValue ^ 0xffff_ffff] {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        data.append(payload)
        connection?.send(content: data, completion: .contentProcessed { _ in })
    }

    private func finishConnect(_ result: Result<Void, Error>) {
        lock.lock()
        let continuation = connectContinuation
        connectContinuation = nil
        lock.unlock()
        continuation?.resume(with: result)
    }

    private func finishCommand(_ localID: UInt32, _ result: Result<Void, Error>) {
        lock.lock()
        let continuation = commandContinuations.removeValue(forKey: localID)
        lock.unlock()
        continuation?.resume(with: result)
    }

    private func emit(_ state: ConnectionState) {
        DispatchQueue.main.async { [weak self] in self?.onStateChange?(state) }
    }

    // MARK: - Clave RSA para ADB

    private func privateKey() throws -> SecKey {
        let service = "com.miguel.mandotv.adb"
        let account = "private-key"
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
           let data = item as? Data {
            let attributes: [String: Any] = [
                kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
                kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
                kSecAttrKeySizeInBits as String: 2048
            ]
            var error: Unmanaged<CFError>?
            if let key = SecKeyCreateWithData(data as CFData, attributes as CFDictionary, &error) {
                return key
            }
        }

        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
            throw RemoteError.message("No se pudo crear la clave de emparejamiento.")
        }
        if let data = SecKeyCopyExternalRepresentation(key, &error) as Data? {
            let addQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
            ]
            SecItemDelete(query as CFDictionary)
            SecItemAdd(addQuery as CFDictionary, nil)
        }
        return key
    }

    private func sign(token: Data) throws -> Data {
        let key = try privateKey()
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(
            key, .rsaSignatureDigestPKCS1v15SHA1, token as CFData, &error) as Data? else {
            throw RemoteError.message("No se pudo firmar el emparejamiento con Fire TV.")
        }
        return signature
    }

    /// Formato de clave pública que espera Android ADB.
    private func androidPublicKeyData() throws -> Data {
        let privateKey = try privateKey()
        guard let publicKey = SecKeyCopyPublicKey(privateKey) else {
            throw RemoteError.message("No se pudo leer la clave pública.")
        }
        var error: Unmanaged<CFError>?
        guard let der = SecKeyCopyExternalRepresentation(publicKey, &error) as Data? else {
            throw RemoteError.message("No se pudo exportar la clave pública.")
        }
        let (modulus, exponent) = try parseRSAPublicKey(der)
        let modulus256 = Data(repeating: 0, count: max(0, 256 - modulus.count)) + modulus.suffix(256)
        let modulusWords = littleEndianWords(modulus256)
        let rrWords = montgomeryRR(modulusWords: modulusWords)

        var inverse: UInt32 = 1
        for _ in 0..<5 { inverse = inverse &* (2 &- modulusWords[0] &* inverse) }
        let n0inv = 0 &- inverse

        var binary = Data()
        func append32(_ value: UInt32) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { binary.append(contentsOf: $0) }
        }
        append32(UInt32(modulusWords.count))
        append32(n0inv)
        modulusWords.forEach(append32)
        rrWords.forEach(append32)
        append32(exponent)

        var result = Data(binary.base64EncodedString().utf8)
        result.append(Data(" mando@iphone\0".utf8))
        return result
    }

    private func parseRSAPublicKey(_ der: Data) throws -> (modulus: Data, exponent: UInt32) {
        let bytes = [UInt8](der)
        var index = 0
        func readLength() throws -> Int {
            guard index < bytes.count else { throw RemoteError.message("Clave pública no válida.") }
            let first = Int(bytes[index]); index += 1
            if first < 0x80 { return first }
            let count = first & 0x7f
            guard count > 0, count <= 4, index + count <= bytes.count else {
                throw RemoteError.message("Clave pública no válida.")
            }
            var value = 0
            for _ in 0..<count { value = (value << 8) | Int(bytes[index]); index += 1 }
            return value
        }
        func readInteger() throws -> Data {
            guard index < bytes.count, bytes[index] == 0x02 else {
                throw RemoteError.message("Clave pública no válida.")
            }
            index += 1
            let length = try readLength()
            guard index + length <= bytes.count else { throw RemoteError.message("Clave pública no válida.") }
            var value = Data(bytes[index..<(index + length)])
            index += length
            while value.count > 1, value.first == 0 { value.removeFirst() }
            return value
        }
        guard bytes.first == 0x30 else { throw RemoteError.message("Clave pública no válida.") }
        index = 1
        _ = try readLength()
        let modulus = try readInteger()
        let exponentData = try readInteger()
        var exponent: UInt32 = 0
        for byte in exponentData { exponent = (exponent << 8) | UInt32(byte) }
        return (modulus, exponent)
    }

    private func littleEndianWords(_ bigEndian: Data) -> [UInt32] {
        let little = [UInt8](bigEndian.reversed())
        return stride(from: 0, to: little.count, by: 4).map { offset in
            var word: UInt32 = 0
            for i in 0..<4 where offset + i < little.count {
                word |= UInt32(little[offset + i]) << UInt32(i * 8)
            }
            return word
        }
    }

    /// rr = 2^(2*2048) mod n, en palabras little-endian.
    private func montgomeryRR(modulusWords n: [UInt32]) -> [UInt32] {
        var r = [UInt32](repeating: 0, count: n.count + 1)
        r[0] = 1
        let modulus = n + [0]
        func greaterOrEqual(_ a: [UInt32], _ b: [UInt32]) -> Bool {
            for i in stride(from: a.count - 1, through: 0, by: -1) {
                if a[i] != b[i] { return a[i] > b[i] }
            }
            return true
        }
        func subtract(_ a: inout [UInt32], _ b: [UInt32]) {
            var borrow: Int64 = 0
            for i in 0..<a.count {
                var value = Int64(a[i]) - Int64(b[i]) - borrow
                if value < 0 { value += 1 << 32; borrow = 1 } else { borrow = 0 }
                a[i] = UInt32(value)
            }
        }
        for _ in 0..<4096 {
            var carry: UInt32 = 0
            for i in 0..<r.count {
                let newCarry = r[i] >> 31
                r[i] = (r[i] << 1) | carry
                carry = newCarry
            }
            if greaterOrEqual(r, modulus) { subtract(&r, modulus) }
        }
        return Array(r.prefix(n.count))
    }
}
