import SwiftUI

struct ContentView: View {
    @StateObject private var model = RemoteViewModel()
    @State private var showingAddDevice = false
    @State private var editingDevice: TVDevice?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    deviceHeader
                    if model.selectedDevice == nil {
                        emptyState
                    } else {
                        connectionCard
                        remoteControls
                        appsCard
                        textCard
                        setupCard
                    }
                }
                .padding()
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Mando TV")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAddDevice = true } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Añadir dispositivo")
                }
            }
            .sheet(isPresented: $showingAddDevice) {
                DeviceFormView(device: nil) { model.add($0) }
            }
            .sheet(item: $editingDevice) { device in
                DeviceFormView(device: device) { model.update($0) }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var deviceHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("LG webOS y Fire TV por wifi")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if !model.devices.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(model.devices) { device in
                            Button {
                                model.select(device)
                            } label: {
                                Label(device.name, systemImage: device.kind.icon)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(model.selectedDevice?.id == device.id ? Color.accentColor : Color.white.opacity(0.12),
                                                in: Capsule())
                                    .foregroundStyle(.white)
                            }
                            .contextMenu {
                                Button("Editar") { editingDevice = device }
                                Button("Eliminar", role: .destructive) { model.delete(device) }
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "tv.and.hifispeaker.fill")
                .font(.system(size: 54))
                .foregroundStyle(.secondary)
            Text("Añade tu LG o tu Fire TV")
                .font(.title3.bold())
            Text("Necesitas su dirección IP y que el iPhone esté en la misma wifi.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Añadir dispositivo") { showingAddDevice = true }
                .buttonStyle(.borderedProminent)
        }
        .padding(.vertical, 50)
    }

    private var connectionCard: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(model.state.isConnected ? Color.green : Color.orange)
                .frame(width: 12, height: 12)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.selectedDevice?.name ?? "")
                    .font(.headline)
                Text(model.state.text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.state.isConnected {
                Button("Desconectar") { model.disconnect() }
                    .buttonStyle(.bordered)
            } else {
                Button("Conectar") { model.connect() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
    }

    private var remoteControls: some View {
        VStack(spacing: 18) {
            HStack {
                remoteButton(.power, icon: "power", label: "Encendido", tint: .red)
                Spacer()
                remoteButton(.inputHDMI1, icon: "cable.connector", label: "HDMI 1")
                remoteButton(.inputHDMI2, icon: "cable.connector", label: "HDMI 2")
                remoteButton(.inputHDMI3, icon: "cable.connector", label: "HDMI 3")
            }

            HStack(spacing: 12) {
                remoteButton(.home, icon: "house.fill", label: "Inicio")
                remoteButton(.menu, icon: "line.3.horizontal", label: "Menú")
                remoteButton(.info, icon: "info.circle", label: "Info")
                remoteButton(.exit, icon: "xmark.circle", label: "Salir")
            }

            VStack(spacing: 10) {
                remoteButton(.up, icon: "chevron.up", label: "Arriba", large: true)
                HStack(spacing: 10) {
                    remoteButton(.left, icon: "chevron.left", label: "Izquierda", large: true)
                    Button { model.send(.ok) } label: {
                        Text("OK")
                            .font(.title3.bold())
                            .frame(width: 86, height: 86)
                            .background(Color.accentColor, in: Circle())
                            .foregroundStyle(.white)
                    }
                    remoteButton(.right, icon: "chevron.right", label: "Derecha", large: true)
                }
                remoteButton(.down, icon: "chevron.down", label: "Abajo", large: true)
            }

            HStack(spacing: 12) {
                VStack(spacing: 8) {
                    Text("Volumen").font(.caption).foregroundStyle(.secondary)
                    remoteButton(.volumeUp, icon: "speaker.wave.3.fill", label: "Subir volumen")
                    remoteButton(.mute, icon: "speaker.slash.fill", label: "Silencio")
                    remoteButton(.volumeDown, icon: "speaker.wave.1.fill", label: "Bajar volumen")
                }
                Spacer()
                remoteButton(.back, icon: "arrow.uturn.backward", label: "Atrás", large: true)
                Spacer()
                VStack(spacing: 8) {
                    Text("Canal").font(.caption).foregroundStyle(.secondary)
                    remoteButton(.channelUp, icon: "chevron.up", label: "Canal siguiente")
                    remoteButton(.playPause, icon: "playpause.fill", label: "Reproducir o pausar")
                    remoteButton(.channelDown, icon: "chevron.down", label: "Canal anterior")
                }
            }

            HStack(spacing: 12) {
                remoteButton(.rewind, icon: "backward.fill", label: "Retroceder")
                remoteButton(.play, icon: "play.fill", label: "Reproducir")
                remoteButton(.pause, icon: "pause.fill", label: "Pausar")
                remoteButton(.stop, icon: "stop.fill", label: "Parar")
                remoteButton(.fastForward, icon: "forward.fill", label: "Avanzar")
            }
        }
        .padding()
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 24))
    }

    private func remoteButton(_ button: RemoteButton, icon: String, label: String,
                              tint: Color = .white, large: Bool = false) -> some View {
        Button { model.send(button) } label: {
            Image(systemName: icon)
                .font(large ? .title2 : .headline)
                .foregroundStyle(tint)
                .frame(width: large ? 72 : 56, height: large ? 72 : 56)
                .background(Color.white.opacity(0.12), in: Circle())
        }
        .accessibilityLabel(label)
    }

    private var appsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Aplicaciones").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], spacing: 10) {
                appButton(.netflix, "Netflix")
                appButton(.primeVideo, "Prime Video")
                appButton(.youtube, "YouTube")
                appButton(.disneyPlus, "Disney+")
                appButton(.plex, "Plex")
            }
        }
        .padding()
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
    }

    private func appButton(_ button: RemoteButton, _ title: String) -> some View {
        Button(title) { model.send(button) }
            .buttonStyle(.bordered)
            .frame(maxWidth: .infinity)
    }

    private var textCard: some View {
        HStack {
            TextField("Escribir en la tele…", text: $model.textToSend)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.send)
                .onSubmit { model.sendText() }
            Button("Enviar") { model.sendText() }
                .buttonStyle(.borderedProminent)
        }
    }

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Antes de conectar", systemImage: "wifi")
                .font(.headline)
            if model.selectedDevice?.kind == .lg {
                Text("En la LG activa LG Connect Apps y, para encenderla, «Encender con móvil / Turn on via Wi-Fi». La primera vez acepta el aviso en pantalla. Para el encendido añade también la dirección MAC al editar el dispositivo.")
            } else {
                Text("En Fire TV ve a Ajustes → Mi Fire TV → Acerca de y pulsa 7 veces sobre el nombre. Después, en Opciones de desarrollador, activa «Depuración ADB». La primera vez acepta «Permitir depuración USB» y marca «Permitir siempre».")
            }
            Text("El iPhone y el dispositivo deben estar en la misma wifi. Bluetooth no se usa: iOS no permite convertir el iPhone en un mando Bluetooth genérico.")
                .foregroundStyle(.secondary)
        }
        .font(.subheadline)
        .padding()
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
    }
}

struct DeviceFormView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var kind: TVKind
    @State private var ipAddress: String
    @State private var macAddress: String
    private let original: TVDevice?
    private let onSave: (TVDevice) -> Void

    init(device: TVDevice?, onSave: @escaping (TVDevice) -> Void) {
        original = device
        self.onSave = onSave
        _name = State(initialValue: device?.name ?? "")
        _kind = State(initialValue: device?.kind ?? .lg)
        _ipAddress = State(initialValue: device?.ipAddress ?? "")
        _macAddress = State(initialValue: device?.macAddress ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nombre, por ejemplo: LG salón", text: $name)
                Picker("Tipo", selection: $kind) {
                    ForEach(TVKind.allCases) { Text($0.rawValue).tag($0) }
                }
                TextField("Dirección IP, por ejemplo: 192.168.1.50", text: $ipAddress)
                    .keyboardType(.decimalPad)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if kind == .lg {
                    TextField("Dirección MAC para encender (opcional)", text: $macAddress)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                }
                Section {
                    Text(kind == .lg
                         ? "La IP y la MAC están en Ajustes → General → Red → Estado de la conexión wifi de la LG."
                         : "La IP está en Ajustes → Mi Fire TV → Acerca de → Red.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(original == nil ? "Añadir dispositivo" : "Editar dispositivo")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        var device = original ?? TVDevice(name: "", kind: kind, ipAddress: "")
                        device.name = name.trimmingCharacters(in: .whitespaces).isEmpty ? kind.rawValue : name
                        device.kind = kind
                        device.ipAddress = ipAddress.trimmingCharacters(in: .whitespaces)
                        device.macAddress = macAddress.trimmingCharacters(in: .whitespaces)
                        onSave(device)
                        dismiss()
                    }
                    .disabled(ipAddress.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
