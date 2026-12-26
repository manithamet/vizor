//
//  SetupWindow.swift
//  Vizor
//
//  "Connect Spotify": a short wizard, one step per screen, that checks itself.
//  Spotify only lets individual developers' apps sign in a handful of people,
//  so each person uses their own free Spotify developer app (their own Client
//  ID). The wizard hands them every value to copy, validates what they paste,
//  spots a wrong redirect URI, and tests access right after signing in.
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
                contentRect: NSRect(x: 0, y: 0, width: SetupView.size.width, height: SetupView.size.height),
                styleMask: [.titled, .closable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            w.title = "Connect Spotify"
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            window = w
        }
        // Start from the right step each time, unless setup is already on screen.
        if let w = window, !w.isVisible {
            w.contentView = NSHostingView(rootView: SetupView())
            w.center()
        }
        if let window { DockPresence.track(window) }
        window?.makeKeyAndOrderFront(nil)
    }

    func close() { window?.close() }
}

struct SetupView: View {
    static let size = CGSize(width: 520, height: 540)

    enum Step: Int { case welcome, create, clientID, addUser, connect, fixAccess, done }

    @ObservedObject var web = SpotifyWeb.shared
    @State private var step: Step = SpotifyWeb.shared.isConnected ? .done : .welcome
    @State private var draftID: String = SpotifyWeb.shared.clientID

    private var draftIsValid: Bool { SpotifyWeb.isClientIDFormatValid(draftID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StepDots(current: dotIndex, count: 5)
                .padding(.bottom, 20)
                .opacity(step == .welcome ? 0 : 1)

            Group {
                switch step {
                case .welcome: welcome
                case .create: create
                case .clientID: clientID
                case .addUser: addUser
                case .connect: connect
                case .fixAccess: fixAccess
                case .done: done
                }
            }
            .id(step)
            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 24)),
                                    removal: .opacity))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider().padding(.bottom, 14)
            footer
        }
        .padding(.horizontal, 28)
        .padding(.top, 36)
        .padding(.bottom, 20)
        .frame(width: Self.size.width, height: Self.size.height)
        .animation(.spring(response: 0.35, dampingFraction: 0.88), value: step)
        .onChange(of: web.isConnected) { route() }
        .onChange(of: web.isChecking) { route() }
        .onChange(of: web.issue) { route() }
        // Coming back from the browser with the Client ID copied: fill it in.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            pickUpCopiedClientID()
        }
        .onChange(of: step) { if step == .clientID { pickUpCopiedClientID() } }
        .task {
            if web.isConnected {
                await web.checkAccess()
                route()
            }
        }
    }

    /// Moves on by itself once sign-in and the access check finish.
    private func route() {
        guard web.isConnected, !web.isChecking else { return }
        switch web.issue {
        case nil:
            if step == .connect || step == .fixAccess { step = .done }
        case .userNotRegistered?, .premiumRequired?, .forbidden?:
            step = .fixAccess
        default:
            break
        }
    }

    private var dotIndex: Int {
        switch step {
        case .welcome, .create: return 0
        case .clientID: return 1
        case .addUser: return 2
        case .connect, .fixAccess: return 3
        case .done: return 4
        }
    }

    // MARK: - Steps

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "heart.circle.fill")
                .font(.system(size: 46))
                .foregroundStyle(spotifyGreen)
                .accessibilityHidden(true)
            StepHeader(title: "Connect your Spotify account",
                       subtitle: "Vizor already plays, pauses, skips, seeks and changes volume. Connecting adds:")
            VStack(alignment: .leading, spacing: 8) {
                Label("Save songs to Liked Songs", systemImage: "heart.fill")
                Label("Repeat one song", systemImage: "repeat.1")
                Label("Play on your phone, speakers or TV", systemImage: "hifispeaker.fill")
            }
            .foregroundStyle(.primary)
            .symbolRenderingMode(.hierarchical)
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Label("About two minutes", systemImage: "clock")
                Label("Needs Spotify Premium", systemImage: "star")
                Label("You make a free Spotify developer app; every value to enter is ready to copy", systemImage: "doc.on.doc")
            }
            .foregroundStyle(.secondary)
        }
    }

    private var create: some View {
        VStack(alignment: .leading, spacing: 14) {
            StepHeader(title: "Create your Spotify app",
                       subtitle: "Open the dashboard, sign in with your Spotify account, and fill in the form with these values.")
            Button {
                NSWorkspace.shared.open(SpotifyWeb.createAppURL)
            } label: {
                Label("Open Spotify Dashboard", systemImage: "arrow.up.forward.app")
            }
            .controlSize(.large)
            VStack(spacing: 8) {
                CopyRow(label: "App name", value: "Vizor")
                CopyRow(label: "App description", value: "Spotify player in my MacBook notch")
                CopyRow(label: "Redirect URI", value: SpotifyWeb.redirectURI, note: "Paste, then click Add")
            }
            Text("Then tick **Web API**, agree to the terms and click **Save**. Vizor fills in the Client ID for you if you copy it on the next page.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var clientID: some View {
        VStack(alignment: .leading, spacing: 14) {
            StepHeader(title: "Paste your Client ID",
                       subtitle: "Your new app's page shows a Client ID under Basic Information. Copy it, then paste it here.")
            HStack(spacing: 8) {
                TextField("32-character Client ID", text: $draftID)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .onSubmit { if draftIsValid { goToConnect() } }
                Button {
                    if let text = NSPasteboard.general.string(forType: .string) {
                        draftID = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                } label: {
                    Label("Paste", systemImage: "doc.on.clipboard")
                }
                .help("Paste the Client ID you copied")
            }
            if !draftID.isEmpty {
                if draftIsValid {
                    Label(pickedUpFromClipboard ? "Found it in your clipboard" : "Looks right",
                          systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.goodNews)
                } else {
                    Label("That doesn't look like a Client ID. It's the 32-character code under Basic Information, not the Client secret.",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Spotify only lets accounts on the app's user list sign in. Doing this
    /// before connecting saves a confusing "not registered" error afterwards.
    private var addUser: some View {
        VStack(alignment: .leading, spacing: 14) {
            StepHeader(title: "Add yourself as a user",
                       subtitle: "Spotify only lets people on your app's user list sign in, even you.")
            Button {
                NSWorkspace.shared.open(web.userManagementURL)
            } label: {
                Label("Open User Management", systemImage: "arrow.up.forward.app")
            }
            .controlSize(.large)
            VStack(alignment: .leading, spacing: 8) {
                Text("1. Type your name and the email address you use for Spotify.")
                Text("2. Click **Add user**.")
                Text("3. Come back here and click **Continue**.")
            }
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(.secondary)
        }
    }

    private var connect: some View {
        VStack(alignment: .leading, spacing: 14) {
            StepHeader(title: "Connect",
                       subtitle: "Vizor opens Spotify in your browser. Click Agree there, then come back here.")

            HStack(spacing: 12) {
                Button {
                    web.clientID = draftID.trimmingCharacters(in: .whitespacesAndNewlines)
                    web.connect()
                } label: {
                    Label("Connect Spotify", systemImage: "link")
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .disabled(web.isConnecting || web.isChecking)

                if web.isConnecting {
                    Button("Cancel") { web.cancelConnect() }
                }
            }

            if web.isConnecting {
                Status(text: "Waiting for you to click Agree in the browser…")
                StillWaitingHint(started: web.connectStartedAt) {
                    web.cancelConnect()
                    step = .create
                }
            } else if web.isChecking {
                Status(text: "Checking your Spotify account…")
            } else if let issue = web.issue, !web.isConnected {
                IssueBox(issue: issue) {
                    switch issue {
                    case .invalidClientID:
                        Button("Change Client ID") { step = .clientID }
                    case .tokenFailed:
                        Button("Check the redirect URI") { step = .create }
                    default:
                        EmptyView()
                    }
                }
            }
        }
    }

    private var fixAccess: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch web.issue {
            case .userNotRegistered?:
                StepHeader(title: "One more Spotify step",
                           subtitle: "Spotify needs your account on your app's user list before it lets Vizor in.")
                VStack(alignment: .leading, spacing: 8) {
                    Text("1. Open **User Management** for your app.")
                    Text("2. Add your name and the email address you use for Spotify, then click **Add user**.")
                    Text("3. Come back and click **Check again**.")
                }
                .fixedSize(horizontal: false, vertical: true)
                Button {
                    NSWorkspace.shared.open(web.userManagementURL)
                } label: {
                    Label("Open User Management", systemImage: "arrow.up.forward.app")
                }
                .controlSize(.large)
            case .premiumRequired?:
                StepHeader(title: "Spotify Premium needed",
                           subtitle: "Spotify only lets personal apps like this one use Liked Songs and repeat one with an active Premium subscription. Everything else in Vizor keeps working without it.")
            default:
                StepHeader(title: "Spotify refused access",
                           subtitle: "Check your app in the Spotify dashboard: Web API should be ticked and the redirect URI should match.")
                Button {
                    NSWorkspace.shared.open(SpotifyWeb.dashboardURL)
                } label: {
                    Label("Open Spotify Dashboard", systemImage: "arrow.up.forward.app")
                }
            }
            if web.isChecking {
                Status(text: "Checking your Spotify account…")
            }
        }
    }

    private var done: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 46))
                .foregroundStyle(spotifyGreen)
                .symbolEffect(.bounce, value: step)
                .accessibilityHidden(true)
            StepHeader(title: "You're connected",
                       subtitle: "Point at the notch and tap ♥ to save a song to Liked Songs, tap repeat until it shows a 1 to repeat one song, or tap the speakers to play somewhere else.")
            if web.isChecking {
                Status(text: "Checking your Spotify account…")
            }
        }
    }

    // MARK: - Footer

    @ViewBuilder private var footer: some View {
        HStack {
            switch step {
            case .welcome:
                Button("Not now") { SetupWindowController.shared.close() }
                Spacer()
                Button("Set up") { step = .create }
                    .keyboardShortcut(.defaultAction)
            case .create:
                Button("Back") { step = .welcome }
                Spacer()
                Button("Continue") { step = .clientID }
                    .keyboardShortcut(.defaultAction)
            case .clientID:
                Button("Back") { step = .create }
                Spacer()
                Button("Continue") { goToConnect() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!draftIsValid)
            case .addUser:
                Button("Back") { step = .clientID }
                Spacer()
                Button("Continue") { step = .connect }
                    .keyboardShortcut(.defaultAction)
            case .connect:
                Button("Back") {
                    web.cancelConnect()
                    step = .addUser
                }
                Spacer()
            case .fixAccess:
                Button("Disconnect") {
                    web.disconnect()
                    step = .connect
                }
                Spacer()
                Button("Check again") {
                    Task { await web.checkAccess(); route() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(web.isChecking)
            case .done:
                Button("Disconnect") {
                    web.disconnect()
                    step = .welcome
                }
                Spacer()
                Button("Done") { SetupWindowController.shared.close() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func goToConnect() {
        guard draftIsValid else { return }
        web.clientID = draftID.trimmingCharacters(in: .whitespacesAndNewlines)
        step = .addUser
    }

    @State private var pickedUpFromClipboard = false

    /// On the Client ID step, a 32-character code in the clipboard is almost
    /// certainly the Client ID just copied from Spotify, so fill it in.
    private func pickUpCopiedClientID() {
        guard step == .clientID, !draftIsValid,
              let text = NSPasteboard.general.string(forType: .string)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              SpotifyWeb.isClientIDFormatValid(text)
        else { return }
        draftID = text
        pickedUpFromClipboard = true
    }
}

// MARK: - Pieces

private struct StepHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct StepDots: View {
    let current: Int
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i <= current ? Color.goodNews : Color.secondary.opacity(0.3))
                    .frame(width: i == current ? 18 : 6, height: 6)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(current + 1) of \(count)")
    }
}

/// A value to type into Spotify's form, with its own Copy button.
private struct CopyRow: View {
    let label: String
    let value: String
    var note: String?
    @State private var copied = false

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Text(value)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(1)
                if let note {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(value, forType: .string)
                copied = true
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    copied = false
                }
            } label: {
                Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .contentTransition(.symbolEffect(.replace))
                    .frame(minWidth: 64)
            }
            .accessibilityLabel(copied ? "Copied \(label)" : "Copy \(label)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.quaternary.opacity(0.6)))
    }
}

private struct Status: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(text).foregroundStyle(.secondary)
        }
    }
}

/// After 30 seconds without a reply, the likely cause is a redirect URI that
/// doesn't match: Spotify then shows an error page and never comes back.
private struct StillWaitingHint: View {
    let started: Date?
    let backToSetup: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            if let started, context.date.timeIntervalSince(started) >= 30 {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Seeing “INVALID_CLIENT: Invalid redirect URI” in the browser? Your Spotify app's redirect URI must be exactly:")
                        .fixedSize(horizontal: false, vertical: true)
                    CopyRow(label: "Redirect URI", value: SpotifyWeb.redirectURI)
                    Button("Back to app setup", action: backToSetup)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.12)))
                .transition(.opacity)
            }
        }
    }
}

private struct IssueBox<Actions: View>: View {
    let issue: ConnectionIssue
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(issue.text, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.warning)
                .fixedSize(horizontal: false, vertical: true)
            actions
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.12)))
    }
}
