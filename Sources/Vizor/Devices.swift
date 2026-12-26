//
//  Devices.swift
//  Vizor
//
//  Spotify Connect: see which phones, speakers, TVs and computers can play,
//  and move the music to one of them from the open player.
//  Needs the Spotify connection (and Premium, as Spotify requires).
//

import SwiftUI

@MainActor
final class DeviceStore: ObservableObject {
    static let shared = DeviceStore()

    enum State: Equatable {
        case idle, loading, loaded([SpotifyWeb.Device]), failed
    }

    @Published private(set) var state: State = .idle
    /// The device playback is moving to, while Spotify catches up.
    @Published private(set) var switchingTo: String?

    /// Asks Spotify for the current list. Devices come and go (a phone app
    /// closing, a speaker waking), so this reloads each time the list opens.
    func load() {
        if case .loaded = state {} else { state = .loading }
        Task {
            guard let devices = await SpotifyWeb.shared.devices() else {
                if case .loaded = state { return }
                state = .failed
                return
            }
            state = .loaded(devices)
        }
    }

    func transfer(to device: SpotifyWeb.Device) {
        guard let id = device.id, !device.is_active, switchingTo == nil else { return }
        switchingTo = id
        Task {
            let ok = await SpotifyWeb.shared.transferPlayback(to: id)
            // Spotify takes a moment to report the new active device.
            try? await Task.sleep(for: .milliseconds(ok ? 900 : 0))
            if let devices = await SpotifyWeb.shared.devices() { state = .loaded(devices) }
            switchingTo = nil
            await SpotifyPlayer.shared.refresh()
        }
    }
}

/// The device list, shown in the open player in place of the artwork row.
/// Same height as the lyrics view, so switching between them doesn't jump.
struct DevicesPanel: View {
    @ObservedObject var store = DeviceStore.shared
    @ObservedObject var web = SpotifyWeb.shared
    @ObservedObject var model = NotchModel.shared

    static let rowHeight: CGFloat = 26

    var body: some View {
        Group {
            if !web.isConnected {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Connect Spotify to play on your phone, speakers or TV.")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                    Button("Connect Spotify…") {
                        NotchWindowController.shared.dismiss()
                        SetupWindowController.shared.show()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(model.colour)
                }
            } else {
                switch store.state {
                case .idle, .loading:
                    status(spinner: true, "Looking for devices…")
                case .failed:
                    HStack(spacing: 10) {
                        status(spinner: false, "Couldn't reach Spotify")
                        Button("Try again") { store.load() }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                case .loaded(let devices) where devices.isEmpty:
                    status(spinner: false, "No devices. Open Spotify on another device first.")
                case .loaded(let devices):
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            ForEach(devices.sorted { $0.is_active && !$1.is_active }, id: \.name) { row($0) }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: LyricsPanel.height, alignment: .topLeading)
        .onAppear { store.load() }
    }

    private func row(_ device: SpotifyWeb.Device) -> some View {
        let switching = store.switchingTo != nil && store.switchingTo == device.id
        let usable = device.id != nil && device.is_restricted != true
        return Button { store.transfer(to: device) } label: {
            HStack(spacing: 10) {
                Image(systemName: device.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 20)
                Text(device.name)
                    .font(.system(size: 14, weight: device.is_active ? .bold : .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                if switching {
                    ProgressView().controlSize(.small)
                } else if device.is_active {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .symbolEffect(.variableColor.iterative, options: .repeating)
                }
            }
            .foregroundStyle(device.is_active ? model.colour : .white.opacity(usable ? 0.8 : 0.35))
            .frame(height: Self.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(!usable || device.is_active)
        .accessibilityLabel(device.is_active ? "\(device.name), playing here" : "Play on \(device.name)")
    }

    private func status(spinner: Bool, _ text: String) -> some View {
        HStack(spacing: 8) {
            if spinner { ProgressView().controlSize(.small) }
            Text(text)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.45))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: Self.rowHeight)
    }
}

#if VIZOR_RENDER
extension DeviceStore {
    func setSample(_ devices: [SpotifyWeb.Device]) { state = .loaded(devices) }
}
#endif
