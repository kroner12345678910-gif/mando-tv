import Foundation
import SwiftUI
import UIKit

@MainActor
final class RemoteViewModel: ObservableObject {
    @Published var devices: [TVDevice] = [] { didSet { saveDevices() } }
    @Published var selectedDeviceID: UUID?
    @Published var state: ConnectionState = .disconnected
    @Published var textToSend = ""

    private let lgClient = LGWebOSClient()
    private let fireClient = FireTVADBClient()
    private let defaultsKey = "saved-tv-devices"

    init() {
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let saved = try? JSONDecoder().decode([TVDevice].self, from: data) {
            devices = saved
            selectedDeviceID = saved.first?.id
        }
        lgClient.onStateChange = { [weak self] state in
            Task { @MainActor in self?.state = state }
        }
        fireClient.onStateChange = { [weak self] state in
            Task { @MainActor in self?.state = state }
        }
    }

    var selectedDevice: TVDevice? {
        devices.first { $0.id == selectedDeviceID } ?? devices.first
    }

    func add(_ device: TVDevice) {
        devices.append(device)
        selectedDeviceID = device.id
    }

    func update(_ device: TVDevice) {
        guard let index = devices.firstIndex(where: { $0.id == device.id }) else { return }
        devices[index] = device
    }

    func delete(_ device: TVDevice) {
        devices.removeAll { $0.id == device.id }
        if selectedDeviceID == device.id { selectedDeviceID = devices.first?.id }
    }

    func select(_ device: TVDevice) {
        disconnect()
        selectedDeviceID = device.id
    }

    func connect() {
        guard let device = selectedDevice else { return }
        Task {
            do {
                switch device.kind {
                case .lg: try await lgClient.connect(to: device)
                case .fireTV: try await fireClient.connect(to: device)
                }
                state = .connected
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    func disconnect() {
        lgClient.disconnect()
        fireClient.disconnect()
        state = .disconnected
    }

    func send(_ button: RemoteButton) {
        guard let device = selectedDevice else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if button == .power, device.kind == .lg, !state.isConnected {
            do {
                try WakeOnLAN.wake(macAddress: device.macAddress)
                state = .waitingForTV("Enviado el aviso de encendido a la LG. Espera unos segundos y conecta.")
            } catch {
                state = .failed(error.localizedDescription)
            }
            return
        }
        Task {
            do {
                switch device.kind {
                case .lg: try await lgClient.send(button)
                case .fireTV: try await fireClient.send(button)
                }
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    func sendText() {
        guard let device = selectedDevice, !textToSend.isEmpty else { return }
        let text = textToSend
        Task {
            do {
                switch device.kind {
                case .lg: try await lgClient.sendText(text)
                case .fireTV: try await fireClient.sendText(text)
                }
                textToSend = ""
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    private func saveDevices() {
        if let data = try? JSONEncoder().encode(devices) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }
}
