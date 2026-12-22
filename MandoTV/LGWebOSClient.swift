import Foundation

/// Cliente LG webOS SSAP por wifi.
/// Prueba primero wss://IP:3001 (webOS moderno) y después ws://IP:3000.
final class LGWebOSClient: NSObject, URLSessionDelegate {
    var onStateChange: ((ConnectionState) -> Void)?

    private var device: TVDevice?
    private var session: URLSession?
    private var socket: URLSessionWebSocketTask?
    private var pointerSocket: URLSessionWebSocketTask?
    private var requestID = 0
    private var registered = false
    private var connectContinuation: CheckedContinuation<Void, Error>?
    private var triedInsecureFallback = false
    private var currentAttemptSecure = true
    private let lock = NSLock()

    func connect(to device: TVDevice) async throws {
        disconnect()
        self.device = device
        triedInsecureFallback = false
        emit(.connecting)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            lock.lock(); connectContinuation = continuation; lock.unlock()
            startAttempt(secure: true)
        }
        emit(.connected)
    }

    func disconnect() {
        pointerSocket?.cancel(with: .goingAway, reason: nil)
        socket?.cancel(with: .goingAway, reason: nil)
        session?.invalidateAndCancel()
        pointerSocket = nil
        socket = nil
        session = nil
        registered = false
        finishConnect(.failure(RemoteError.message("Conexión cerrada.")))
    }

    private func startAttempt(secure: Bool) {
        guard let device else {
            finishConnect(.failure(RemoteError.invalidAddress))
            return
        }
        currentAttemptSecure = secure
        let scheme = secure ? "wss" : "ws"
        let port = secure ? 3001 : 3000
        guard let url = URL(string: "\(scheme)://\(device.ipAddress):\(port)") else {
            finishConnect(.failure(RemoteError.invalidAddress))
            return
        }
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 12
        let newSession = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        session = newSession
        let task = newSession.webSocketTask(with: url)
        socket = task
        task.resume()
        receiveLoop(on: task)
        sendRegistration()
        DispatchQueue.global().asyncAfter(deadline: .now() + 60) { [weak self] in
            guard let self, !self.registered, self.socket === task else { return }
            if secure && !self.triedInsecureFallback {
                self.triedInsecureFallback = true
                task.cancel(with: .goingAway, reason: nil)
                self.startAttempt(secure: false)
            } else {
                self.finishConnect(.failure(RemoteError.timeout))
            }
        }
    }

    private func sendRegistration() {
        guard let device else { return }
        let key = UserDefaults.standard.string(forKey: "lg-client-key-\(device.ipAddress)")
        var payload: [String: Any] = [
            "forcePairing": false,
            "pairingType": "PROMPT",
            "manifest": [
                "manifestVersion": 1,
                "appVersion": "1.0",
                "signed": [
                    "created": "20261222",
                    "appId": "com.miguel.mandotv",
                    "vendorId": "com.miguel",
                    "localizedAppNames": ["": "Mando TV"],
                    "localizedVendorNames": ["": "Miguel"],
                    "permissions": [
                        "CONTROL_AUDIO", "CONTROL_DISPLAY", "CONTROL_INPUT_JOYSTICK",
                        "CONTROL_INPUT_MEDIA_PLAYBACK", "CONTROL_INPUT_MEDIA_RECORDING",
                        "CONTROL_INPUT_TV", "CONTROL_POWER", "READ_APP_STATUS",
                        "READ_CURRENT_CHANNEL", "READ_INPUT_DEVICE_LIST",
                        "READ_NETWORK_STATE", "READ_RUNNING_APPS", "READ_TV_CHANNEL_LIST",
                        "WRITE_NOTIFICATION_TOAST", "CONTROL_INPUT_TEXT", "CONTROL_MOUSE_AND_KEYBOARD"
                    ],
                    "serial": "1"
                ],
                "permissions": [
                    "CONTROL_AUDIO", "CONTROL_DISPLAY", "CONTROL_INPUT_JOYSTICK",
                    "CONTROL_INPUT_MEDIA_PLAYBACK", "CONTROL_INPUT_TV", "CONTROL_POWER",
                    "READ_APP_STATUS", "READ_CURRENT_CHANNEL", "READ_INPUT_DEVICE_LIST",
                    "READ_NETWORK_STATE", "READ_RUNNING_APPS", "READ_TV_CHANNEL_LIST",
                    "WRITE_NOTIFICATION_TOAST", "CONTROL_INPUT_TEXT", "CONTROL_MOUSE_AND_KEYBOARD"
                ]
            ]
        ]
        if let key { payload["client-key"] = key }
        sendJSON(["id": nextID(), "type": "register", "payload": payload])
        emit(.waitingForTV("Si la LG muestra un aviso, acepta la conexión con el mando físico."))
    }

    private func receiveLoop(on task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                if self.registered {
                    self.emit(.failed("Se perdió la conexión con la LG."))
                    self.registered = false
                } else if self.socket === task {
                    if self.currentAttemptSecure && !self.triedInsecureFallback {
                        self.triedInsecureFallback = true
                        self.startAttempt(secure: false)
                    } else {
                        self.finishConnect(.failure(error))
                    }
                }
            case .success(let message):
                if case .string(let text) = message { self.handle(text) }
                if self.socket === task { self.receiveLoop(on: task) }
            }
        }
    }

    private func handle(_ text: String) {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let type = object["type"] as? String
        let payload = object["payload"] as? [String: Any] ?? [:]

        if type == "registered" {
            if let key = payload["client-key"] as? String, let device {
                UserDefaults.standard.set(key, forKey: "lg-client-key-\(device.ipAddress)")
            }
            registered = true
            requestPointerSocket()
            finishConnect(.success(()))
            return
        }
        if let socketPath = payload["socketPath"] as? String,
           let url = URL(string: socketPath), let session {
            let task = session.webSocketTask(with: url)
            pointerSocket = task
            task.resume()
            pointerReceiveLoop(on: task)
        }
        if type == "error" {
            let message = payload["errorText"] as? String ?? object["error"] as? String ?? "La LG rechazó la conexión."
            if !registered { finishConnect(.failure(RemoteError.message(message))) }
        }
    }

    private func pointerReceiveLoop(on task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self, case .success = result, self.pointerSocket === task else { return }
            self.pointerReceiveLoop(on: task)
        }
    }

    private func requestPointerSocket() {
        request(uri: "ssap://com.webos.service.networkinput/getPointerInputSocket")
    }

    func send(_ button: RemoteButton) async throws {
        guard registered else { throw RemoteError.notConnected }
        switch button {
        case .power:
            request(uri: "ssap://system/turnOff")
        case .volumeUp: request(uri: "ssap://audio/volumeUp")
        case .volumeDown: request(uri: "ssap://audio/volumeDown")
        case .mute: request(uri: "ssap://audio/setMute", payload: ["mute": true])
        case .channelUp: request(uri: "ssap://tv/channelUp")
        case .channelDown: request(uri: "ssap://tv/channelDown")
        case .playPause, .play: request(uri: "ssap://media.controls/play")
        case .pause: request(uri: "ssap://media.controls/pause")
        case .stop: request(uri: "ssap://media.controls/stop")
        case .rewind: request(uri: "ssap://media.controls/rewind")
        case .fastForward: request(uri: "ssap://media.controls/fastForward")
        case .inputHDMI1: switchInput("HDMI_1")
        case .inputHDMI2: switchInput("HDMI_2")
        case .inputHDMI3: switchInput("HDMI_3")
        case .inputHDMI4: switchInput("HDMI_4")
        case .netflix: launchApp("netflix")
        case .primeVideo: launchApp("amazon")
        case .youtube: launchApp("youtube.leanback.v4")
        case .disneyPlus: launchApp("com.disney.disneyplus-prod")
        case .plex: launchApp("cdp-30")
        case .home: try sendPointerButton("HOME")
        case .back: try sendPointerButton("BACK")
        case .menu: try sendPointerButton("MENU")
        case .info: try sendPointerButton("INFO")
        case .exit: try sendPointerButton("EXIT")
        case .up: try sendPointerButton("UP")
        case .down: try sendPointerButton("DOWN")
        case .left: try sendPointerButton("LEFT")
        case .right: try sendPointerButton("RIGHT")
        case .ok: try sendPointerButton("ENTER")
        }
    }

    func sendText(_ text: String) async throws {
        guard registered else { throw RemoteError.notConnected }
        request(uri: "ssap://com.webos.service.ime/insertText",
                payload: ["text": text, "replace": false])
    }

    private func switchInput(_ input: String) {
        request(uri: "ssap://tv/switchInput", payload: ["inputId": input])
    }

    private func launchApp(_ appID: String) {
        request(uri: "ssap://system.launcher/launch", payload: ["id": appID])
    }

    private func sendPointerButton(_ name: String) throws {
        guard let pointerSocket else {
            // Algunas LG tardan unos segundos en abrir el socket de botones.
            requestPointerSocket()
            throw RemoteError.message("La LG aún está preparando los botones. Espera 2 segundos y prueba otra vez.")
        }
        pointerSocket.send(.string("type:button\nname:\(name)\n\n")) { _ in }
    }

    private func request(uri: String, payload: [String: Any] = [:]) {
        var object: [String: Any] = ["id": nextID(), "type": "request", "uri": uri]
        if !payload.isEmpty { object["payload"] = payload }
        sendJSON(object)
    }

    private func sendJSON(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else { return }
        socket?.send(.string(text)) { _ in }
    }

    private func nextID() -> String {
        lock.lock(); defer { lock.unlock() }
        requestID += 1
        return "req-\(requestID)"
    }

    private func finishConnect(_ result: Result<Void, Error>) {
        lock.lock()
        let continuation = connectContinuation
        connectContinuation = nil
        lock.unlock()
        continuation?.resume(with: result)
    }

    private func emit(_ state: ConnectionState) {
        DispatchQueue.main.async { [weak self] in self?.onStateChange?(state) }
    }

    // La LG usa un certificado autofirmado en la red local.
    func urlSession(_ session: URLSession,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              challenge.protectionSpace.host == device?.ipAddress,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
}
