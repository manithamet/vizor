//
//  NotchWindow.swift
//  Vizor
//
//  A borderless panel pinned over the notch. It ignores the mouse except over
//  the visible shape, opens when the pointer moves onto the closed notch, and
//  closes shortly after the pointer leaves the open player.
//
//  Watching every mouse movement on screen cost up to half a CPU core while the
//  mouse moved. Instead an invisible sensor over the closed notch says when the
//  pointer arrives, and only from then until it leaves is its position checked.
//

import AppKit
import Combine
import SwiftUI

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// An invisible window over the closed notch that reports the pointer arriving.
@MainActor
final class NotchSensor {
    private final class View: NSView {
        var onEnter: () -> Void = {}
        override func mouseEntered(with event: NSEvent) { onEnter() }
    }

    private let view = View()
    private let panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
    private(set) var rect = CGRect.zero

    init(below other: NSPanel, onEnter: @escaping () -> Void) {
        view.onEnter = onEnter
        panel.contentView = view
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.level = NSWindow.Level(rawValue: other.level.rawValue - 1)
        panel.collectionBehavior = other.collectionBehavior
        panel.setAccessibilityElement(false)
        arm()
        panel.orderFrontRegardless()
    }

    /// Starts listening, afresh so that an old arrival can't hide the next one.
    func arm() {
        view.trackingAreas.forEach(view.removeTrackingArea)
        view.addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect, .enabledDuringMouseDrag],
            owner: view))
        panel.ignoresMouseEvents = false
    }

    /// Lets clicks through while the pointer is being followed.
    func disarm() { panel.ignoresMouseEvents = true }

    func move(to rect: CGRect) {
        guard rect != self.rect else { return }
        self.rect = rect
        panel.setFrame(rect, display: false)
    }
}

@MainActor
final class NotchWindowController {
    static let shared = NotchWindowController()

    private let model = NotchModel.shared
    private let player = SpotifyPlayer.shared
    private var panel: NotchPanel?
    private var sensor: NotchSensor?
    /// Checks the pointer's position while it's at the notch or the player is open.
    private var follower: Timer?
    private var lastPointer = CGPoint.zero
    private var lastButtons = 0
    private var closeWork: DispatchWorkItem?
    private var openWork: DispatchWorkItem?
    /// Set by `dismiss()`: the pointer is still over the notch, so don't reopen
    /// until it has moved off.
    private var suppressReopen = false
    /// Opened by VoiceOver rather than the pointer: stays open wherever the
    /// pointer is, until it's closed or the pointer comes over it.
    private var heldOpen = false
    /// Slides the peek bump back in after the pointer leaves.
    private var peekHideWork: DispatchWorkItem?
    private var cancellables = Set<AnyCancellable>()

    func show() {
        let panel = NotchPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .mainMenu + 3
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.ignoresMouseEvents = true
        panel.contentView = FirstMouseHostingView(rootView: NotchRootView())
        self.panel = panel

        player.isOpenProvider = { [weak self] in self?.model.isOpen ?? false }
        layout()
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.layout() } }

        // Shades of white follow Increase Contrast (see Theme.swift).
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.model.objectWillChange.send() } }

        // Settings that change the notch's size need a new window frame.
        let settings = VizorSettings.shared
        Publishers.MergeMany([
            settings.$marqueeWidth.map { _ in () }.eraseToAnyPublisher(),
            settings.$showAlbumArt.map { _ in () }.eraseToAnyPublisher(),
            settings.$notchIndicator.map { _ in () }.eraseToAnyPublisher(),
            // The open player's height depends on these.
            settings.$progressStyle.map { _ in () }.eraseToAnyPublisher(),
            settings.$lyricsTextSize.map { _ in () }.eraseToAnyPublisher(),
            settings.$timeAbovePlayhead.map { _ in () }.eraseToAnyPublisher(),
        ])
        .receive(on: RunLoop.main)
        .sink { [weak self] in self?.layout() }
        .store(in: &cancellables)

        // Once the strip is showing again (music resumed elsewhere), drop any
        // leftover peek so it doesn't pop out on the next pause.
        player.$isPlaying.combineLatest(player.$title)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.model.showsClosedNotch, self.model.peekSide != nil else { return }
                self.hidePeek()
            }
            .store(in: &cancellables)

        sensor = NotchSensor(below: panel) { [weak self] in self?.follow() }
        // The closed notch's size follows the song and the settings.
        player.objectWillChange.merge(with: settings.objectWillChange)
            .debounce(for: .milliseconds(50), scheduler: RunLoop.main)
            .sink { [weak self] in self?.placeSensor() }
            .store(in: &cancellables)
        placeSensor()
    }

    // MARK: - Following the pointer

    /// Covers whatever opens the player: the closed notch, or the camera when hidden.
    private func placeSensor() {
        guard let sensor, let screen else { return }
        sensor.move(to: (model.showsClosedNotch ? activeRect(open: false) : cameraRect).intersection(screen.frame))
        if follower == nil, pointerAtNotch { follow() }
    }

    private var pointerAtNotch: Bool {
        (model.showsClosedNotch ? activeRect(open: false) : cameraRect).contains(NSEvent.mouseLocation)
    }

    private func follow() {
        guard follower == nil else { return }
        sensor?.disarm()
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.followTick() }
        }
        timer.tolerance = 0.01
        RunLoop.main.add(timer, forMode: .common)
        follower = timer
        lastPointer = NSEvent.mouseLocation
        lastButtons = NSEvent.pressedMouseButtons
        mouseMoved()
    }

    private func followTick() {
        let pointer = NSEvent.mouseLocation, buttons = NSEvent.pressedMouseButtons
        if pointer != lastPointer || buttons != lastButtons {
            lastPointer = pointer
            lastButtons = buttons
            mouseMoved()
        }
        guard !model.isOpen, model.peekSide == nil, openWork == nil, closeWork == nil, !pointerAtNotch else { return }
        follower?.invalidate(); follower = nil
        suppressReopen = false
        if model.isHovering { model.isHovering = false }
        setIgnoresMouse(true)
        sensor?.arm()
        if pointerAtNotch { follow() }   // it came back in the meantime
    }

    /// Setting this talks to the window server, so only when it changes.
    private func setIgnoresMouse(_ ignores: Bool) {
        if let panel, panel.ignoresMouseEvents != ignores { panel.ignoresMouseEvents = ignores }
    }

    // MARK: - Geometry

    private var screen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }

    private func layout() {
        guard let panel, let screen else { return }
        let frame = screen.frame
        let menuBarHeight = frame.maxY - screen.visibleFrame.maxY
        let notchHeight = screen.safeAreaInsets.top > 0 ? screen.safeAreaInsets.top : max(menuBarHeight, 24)
        var notchWidth: CGFloat = 180
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            notchWidth = frame.width - left.width - right.width
        }
        model.notchWidth = notchWidth
        model.notchHeight = notchHeight
        model.hasHardwareNotch = screen.safeAreaInsets.top > 0

        let size = CGSize(width: model.maxOpenSize.width + 40, height: model.maxOpenSize.height + 30)
        panel.setFrame(CGRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height,
                              width: size.width, height: size.height), display: true)
        placeSensor()
    }

    /// The visible shape in screen coordinates.
    private func activeRect(open: Bool) -> CGRect {
        topRect(open ? model.openSize : model.closedSize)
    }

    private func topRect(_ size: CGSize, offset: CGFloat = 0) -> CGRect {
        guard let screen else { return .zero }
        // A little past the top, so a pointer pushed against the edge counts.
        return CGRect(x: screen.frame.midX + offset - size.width / 2, y: screen.frame.maxY - size.height,
                      width: size.width, height: size.height + 2)
    }

    /// The camera housing (or where it would be), a little wider so the edges count.
    private var cameraRect: CGRect { topRect(model.restingSize).insetBy(dx: -6, dy: 0) }
    private var peekRect: CGRect { topRect(model.peekSize, offset: model.peekOffset) }

    // MARK: - Hover

    private func mouseMoved() {
        let p = NSEvent.mouseLocation

        // Mid-drag (volume or progress bar) the pointer may wander outside;
        // keep the player open and keep receiving the drag.
        if model.isOpen && NSEvent.pressedMouseButtons != 0 {
            closeWork?.cancel(); closeWork = nil
            return
        }

        if model.isOpen {
            let inside = activeRect(open: true).insetBy(dx: -8, dy: -8).contains(p)
            setIgnoresMouse(!inside)
            if inside {
                heldOpen = false
                closeWork?.cancel(); closeWork = nil
            } else if heldOpen {
                return
            } else if closeWork == nil {
                let work = DispatchWorkItem { [weak self] in self?.setOpen(false) }
                closeWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
            }
        } else if !model.showsClosedNotch {
            restingMoved(p)
        } else {
            if model.peekSide != nil { hidePeek() }
            let over = activeRect(open: false).contains(p)
            if suppressReopen {
                if over { return }
                suppressReopen = false
            }
            let inside = model.showsClosedNotch && over
            setIgnoresMouse(!inside)
            if model.isHovering != inside { model.isHovering = inside }
            if inside {
                if openWork == nil {
                    let work = DispatchWorkItem { [weak self] in
                        guard let self else { return }
                        self.openWork = nil
                        if self.activeRect(open: false).contains(NSEvent.mouseLocation) { self.setOpen(true) }
                    }
                    openWork = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + VizorSettings.shared.hoverDelay.seconds, execute: work)
                }
            } else {
                openWork?.cancel(); openWork = nil
            }
        }
    }

    /// The notch is hidden behind the camera (paused with Hide when paused, or
    /// no music). Pointing there makes a play bump peek out on that side.
    private func restingMoved(_ p: CGPoint) {
        if model.isHovering { model.isHovering = false }
        let peeking = model.peekSide != nil
        let over = cameraRect.contains(p) || (peeking && peekRect.contains(p))

        if suppressReopen {
            if over { setIgnoresMouse(true); return }
            suppressReopen = false
        }
        // Only the bump itself takes clicks.
        setIgnoresMouse(!(peeking && peekRect.contains(p)))

        if over {
            peekHideWork?.cancel(); peekHideWork = nil
            if !peeking, openWork == nil {
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.openWork = nil
                    let mouse = NSEvent.mouseLocation
                    guard !self.model.isOpen, !self.model.showsClosedNotch,
                          self.cameraRect.contains(mouse), let screen = self.screen else { return }
                    self.model.peekSide = mouse.x < screen.frame.midX ? .left : .right
                    self.setIgnoresMouse(!self.peekRect.contains(mouse))
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                }
                openWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + VizorSettings.shared.hoverDelay.seconds, execute: work)
            }
            // The bump stays a bump: Vizor keeps out of the way until asked.
            // Click ▶ to resume; the full player is then a hover away as usual.
        } else {
            openWork?.cancel(); openWork = nil
            if peeking, peekHideWork == nil {
                let work = DispatchWorkItem { [weak self] in self?.hidePeek() }
                peekHideWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
            }
        }
    }

    private func hidePeek() {
        peekHideWork?.cancel(); peekHideWork = nil
        if model.peekSide != nil { model.peekSide = nil }
        if !model.isOpen { setIgnoresMouse(true) }
    }

    /// The bump was clicked: resume, or open Spotify and play. The bump slides
    /// away and nothing reopens until the pointer has left the notch.
    func peekActivated(_ kind: NotchModel.PeekKind) {
        openWork?.cancel(); openWork = nil
        hidePeek()
        suppressReopen = true
        switch kind {
        case .resume: player.resume()
        case .launch: player.launchAndPlay()
        }
    }

    /// Closes the player right away (no linger), e.g. when it opens a window
    /// that it would otherwise cover. It stays closed until the pointer leaves.
    func dismiss() {
        closeWork?.cancel(); closeWork = nil
        openWork?.cancel(); openWork = nil
        hidePeek()
        suppressReopen = true
        setOpen(false)
    }

    /// Opens the player for VoiceOver, which has no pointer to rest on the notch.
    func openForAccessibility() {
        guard model.showsClosedNotch else { return }
        openWork?.cancel(); openWork = nil
        suppressReopen = false
        heldOpen = true   // first, or the pointer being elsewhere would close it again
        setOpen(true)
        AccessibilityNotification.LayoutChanged().post()
    }

    private func setOpen(_ open: Bool) {
        closeWork = nil
        if !open { heldOpen = false }
        guard model.isOpen != open else { return }
        if open {
            peekHideWork?.cancel(); peekHideWork = nil
            model.peekSide = nil
        }
        model.isHovering = false
        if VizorSettings.shared.savesBattery {
            // A plain fade that macOS runs by itself, without Vizor drawing each frame.
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.15
            panel?.contentView?.layer?.add(fade, forKey: "open")
        }
        model.isOpen = open
        setIgnoresMouse(!open)
        if open {
            // A light tap on Force Touch trackpads as the player opens.
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            player.notchOpened()
            follow()
        }
    }
}
