import AppKit
import SwiftUI

/// Copy of Apple's Sound menu (menu bar / Control Center), with an Apps section added.
struct MixerView: View {
    @ObservedObject var mixer: Mixer

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Sound").font(.system(size: 13, weight: .bold))
                .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 4)
            HStack(spacing: 8) {
                Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                Slider(value: Binding(get: { Double(mixer.master) }, set: { mixer.setMaster(Float($0)) }))
                Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
            }
            .font(.system(size: 13))
            .disabled(!mixer.hasMaster)
            .padding(.horizontal, 14).padding(.bottom, 8)

            if mixer.permission != .granted {
                separator
                permissionRow
            } else {
                separator
                header("Apps")
                if mixer.apps.isEmpty {
                    Text("No app is playing sound")
                        .font(.system(size: 13)).foregroundStyle(.tertiary)
                        .padding(.horizontal, 14).padding(.bottom, 4)
                }
                ForEach(mixer.apps) { appRow($0) }
                    .padding(.horizontal, 14).padding(.vertical, 3)
                Spacer().frame(height: 6)
            }

            separator
            header("Output")
            ForEach(mixer.devices) { device in
                DeviceRow(device: device, selected: device.id == mixer.defaultDeviceID, battery: mixer.battery[device.uid]) {
                    mixer.selectDefault(device)
                }
            }
            Spacer().frame(height: 4)

            separator
            MenuRow(title: "Sound Settings…") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension")!)
            }
            .padding(.bottom, 6)
        }
        .frame(width: 300)
        .glassEffect(.regular, in: .rect(cornerRadius: 14))
    }

    private var separator: some View {
        Divider().padding(.horizontal, 14).padding(.vertical, 4)
    }

    private func header(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14).padding(.top, 2).padding(.bottom, 4)
    }

    private func appRow(_ app: AppRow) -> some View {
        let muted = mixer.isMuted(app.id)
        let route = mixer.route(app.id).flatMap { uid in mixer.devices.first { $0.uid == uid } }
        let eqOn = !Equalizer.isFlat(mixer.eq(app.id))
        return VStack(spacing: 6) { HStack(spacing: 8) {
            Button { mixer.toggleMute(app.id) } label: {
                Image(nsImage: app.icon).resizable().frame(width: 22, height: 22)
                    .opacity(muted ? 0.35 : 1)
            }
            .buttonStyle(.plain)
            .help(app.name)

            Slider(value: Binding(get: { Double(muted ? 0 : mixer.volume(app.id)) },
                                  set: { mixer.setVolume(app.id, Float($0)) }))

            Button { mixer.eqOpen = mixer.eqOpen == app.id ? nil : app.id } label: {
                Image(systemName: "slider.vertical.3")
            }
            .buttonStyle(.plain)
            .foregroundStyle(eqOn || mixer.eqOpen == app.id ? Color.accentColor : .primary)
            .help(Text("Equalizer"))

            Menu {
                Picker("Output", selection: Binding(
                    get: { mixer.route(app.id) ?? "" },
                    set: { mixer.setRoute(app.id, $0.isEmpty ? nil : $0) })) {
                    Text("System Output").tag("")
                    ForEach(mixer.devices) { Text($0.name).tag($0.uid) }
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: route?.symbol ?? "speaker.wave.3.fill")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .foregroundStyle(.secondary)
        }
        if mixer.eqOpen == app.id { EQView(gains: Binding(get: { mixer.eq(app.id) }, set: { mixer.setEQ(app.id, $0) })) }
        }
    }

    private var permissionRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Per-app volume needs access to system audio. Nothing is recorded.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Allow") { mixer.requestPermission() }.controlSize(.small)
        }
        .padding(.horizontal, 14).padding(.vertical, 4)
    }
}

/// Presets plus one vertical slider per band, in dB.
private struct EQView: View {
    @Binding var gains: [Float]

    var body: some View {
        VStack(spacing: 6) {
            Picker("", selection: Binding(
                get: { Equalizer.presets.first { $0.gains == gains }?.name ?? "" },
                set: { name in if let p = Equalizer.presets.first(where: { $0.name == name }) { gains = p.gains } })) {
                ForEach(Equalizer.presets, id: \.name) { Text(LocalizedStringKey($0.name)).tag($0.name) }
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.small)

            HStack(spacing: 0) {
                ForEach(Equalizer.frequencies.indices, id: \.self) { i in
                    VStack(spacing: 2) {
                        Slider(value: Binding(get: { Double(gains[i]) }, set: { v in
                            var g = gains; g[i] = Float(v.rounded()); gains = g
                        }), in: Double(-Equalizer.maxDB)...Double(Equalizer.maxDB))
                        .controlSize(.mini)
                        .frame(width: 72)
                        .rotationEffect(.degrees(-90))
                        .frame(width: 26, height: 72)
                        Text(verbatim: Self.label(Equalizer.frequencies[i]))
                            .font(.system(size: 9)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.bottom, 4)
    }

    private static func label(_ f: Float) -> String { f >= 1000 ? "\(Int(f / 1000))k" : "\(Int(f))" }
}

/// Highlights on hover like a menu item.
private struct MenuRow<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            label
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 9).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6).fill(hover ? Color.primary.opacity(0.1) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 5)
        .onHover { hover = $0 }
    }
}

extension MenuRow where Label == Text {
    init(title: LocalizedStringKey, action: @escaping () -> Void) {
        self.action = action
        self.label = Text(title).font(.system(size: 13))
    }
}

private struct DeviceRow: View {
    let device: OutputDevice
    let selected: Bool
    let battery: Int?
    let action: () -> Void

    var body: some View {
        MenuRow(action: action) {
            HStack(spacing: 10) {
                Image(systemName: device.symbol)
                    .font(.system(size: 12))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(selected ? Color.accentColor : Color.primary.opacity(0.1)))
                    .foregroundStyle(selected ? .white : .primary)
                Text(device.name).font(.system(size: 13)).lineLimit(1)
                if let battery {
                    Spacer(minLength: 6)
                    Text("\(battery) %").font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
    }
}
