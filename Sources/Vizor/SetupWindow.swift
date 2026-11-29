//
//  SetupWindow.swift
//  Vizor
//
//  Step-by-step Spotify connection, shown on first launch and from the menu bar.
//

import AppKit
import SwiftUI

@MainActor
final class SetupWindowController {
    static let shared = SetupWindowController()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 600),
                styleMask: [.titled, .closable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            w.title = "Connect Spotify"
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SetupView())
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func close() { window?.close() }
}

struct SetupView: View {
    @ObservedObject var web = SpotifyWeb.shared
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: web.isConnected ? "checkmark.circle.fill" : "link.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(web.isConnected ? spotifyGreen : .accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(web.isConnected ? "Spotify is connected" : "Connect Vizor to Spotify")
                        .font(.title2.weight(.semibold))
                    Text(web.isConnected
                         ? "Liking songs, repeat-one and shuffle all work from the notch."
                         : "Needed for the heart button and repeat-one. Takes about two minutes. Requires Spotify Premium.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if web.isConnected {
                Spacer()
                HStack {
                    Button("Disconnect") { web.disconnect() }
                    Spacer()
                    Button("Done") { SetupWindowController.shared.close() }
                        .keyboardShortcut(.defaultAction)
                }
            } else {
                steps
            }
        }
        .padding(24)
        .padding(.top, 8)
        .frame(width: 520, height: web.isConnected ? 200 : 600)
    }

    @ViewBuilder private var steps: some View {
        Step(number: 1, title: "Create a Spotify app") {
            Text("Open the Spotify developer dashboard, log in with your Spotify account, and click **Create app**. Any name and description are fine (e.g. “Vizor”).")
            Button("Open Spotify Dashboard") { NSWorkspace.shared.open(SpotifyWeb.dashboardURL) }
        }
        Step(number: 2, title: "Add the redirect URI and tick Web API") {
            Text("In the same form, paste this into **Redirect URIs** and click **Add**, then tick **Web API** and save.")
            HStack {
                Text(SpotifyWeb.redirectURI)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary))
                Button(copied ? "Copied" : "Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(SpotifyWeb.redirectURI, forType: .string)
                    copied = true
                }
            }
        }
        Step(number: 3, title: "Allow your account") {
            Text("Open your new app → **User Management**, and add your own name and the email of your Spotify account.")
        }
        Step(number: 4, title: "Paste the Client ID and connect") {
            Text("Copy the **Client ID** from the app's Basic Information, paste it here, and click Connect. Approve Vizor in the browser.")
            HStack {
                TextField("Client ID", text: $web.clientID)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .disabled(web.isConnecting)
                Button(web.isConnecting ? "Waiting…" : "Connect") { web.connect() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(web.clientID.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        if let message = web.message {
            Text(message)
                .font(.callout)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
    }
}

private struct Step<Content: View>: View {
    let number: Int
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.system(size: 13, weight: .bold))
                .frame(width: 24, height: 24)
                .background(Circle().fill(spotifyGreen.opacity(0.2)))
                .foregroundStyle(spotifyGreen)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                content
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
