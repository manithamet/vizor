//
//  NotchWindow.swift
//  Vizor
//
//  A borderless panel pinned over the notch. It ignores the mouse except over
//  the visible shape, opens when the pointer moves onto the closed notch, and
//  closes shortly after the pointer leaves the open player.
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

@MainActor
final class NotchWindowController {
    static let shared = NotchWindowController()

    private let model = NotchModel.shared
    private let player = SpotifyPlayer.shared
    private var panel: NotchPanel?
    private var monitors: [Any] = []
    private var closeWork: DispatchWorkItem?
    private var openWork: DispatchWorkItem?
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

        // Settings that change the notch's size need a new window frame.
        let settings = VizorSettings.shared
        Publishers.Merge3(
            settings.$marqueeWidth.map { _ in () },
            settings.$showAlbumArt.map { _ in () },
            settings.$showVisualizer.map { _ in () }
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] in self?.layout() }
        .store(in: &cancellables)

        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
            Task { @MainActor in self?.mouseMoved() }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            Task { @MainActor in self?.mouseMoved() }
            return event
        }) { monitors.append(local) }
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

        let size = CGSize(width: model.openSize.width + 40, height: model.openSize.height + 30)
        panel.setFrame(CGRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height,
                              width: size.width, height: size.height), display: true)
    }

    /// The visible shape in screen coordinates.
    private func activeRect(open: Bool) -> CGRect {
        guard let screen else { return .zero }
        let size = open ? model.openSize : model.closedSize
        return CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                      width: size.width, height: size.height)
    }

    // MARK: - Hover

    private func mouseMoved() {
        guard let panel else { return }
        let p = NSEvent.mouseLocation

        // Mid-drag (volume or progress bar) the pointer may wander outside;
        // keep the player open and keep receiving the drag.
        if model.isOpen && NSEvent.pressedMouseButtons != 0 {
            closeWork?.cancel(); closeWork = nil
            return
        }

        if model.isOpen {
            let inside = activeRect(open: true).insetBy(dx: -8, dy: -8).contains(p)
            panel.ignoresMouseEvents = !inside
            if inside {
                closeWork?.cancel(); closeWork = nil
            } else if closeWork == nil {
                let work = DispatchWorkItem { [weak self] in self?.setOpen(false) }
                closeWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
            }
        } else {
            let inside = model.showsClosedNotch && activeRect(open: false).contains(p)
            panel.ignoresMouseEvents = !inside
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

    private func setOpen(_ open: Bool) {
        closeWork = nil
        guard model.isOpen != open else { return }
        model.isHovering = false
        model.isOpen = open
        panel?.ignoresMouseEvents = !open
        if open {
            // A light tap on Force Touch trackpads as the player opens.
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            player.notchOpened()
        }
    }
}
