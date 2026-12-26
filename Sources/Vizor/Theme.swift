//
//  Theme.swift
//  Vizor
//
//  The text sizes and shades of white from DESIGN.md, so every view uses the
//  same few.
//

import AppKit
import SwiftUI

enum TextSize {
    static let body: CGFloat = 13
    static let small: CGFloat = 11
    static let time: CGFloat = 10

    // Chosen in Settings; these are the defaults and limits.
    static let notchDefault = 11.0, notchRange = 10.0...14.0
    static let titleDefault = 15.0, titleRange = 13.0...20.0
    static let lyricsDefault = 18.0, lyricsRange = 14.0...22.0
}

/// The sizes chosen in Settings, and the ones that follow from them.
extension VizorSettings {
    var notchText: CGFloat { CGFloat(notchTextSize) }
    var titleText: CGFloat { CGFloat(titleTextSize) }
    /// 13 pt under the default 15 pt title.
    var artistText: CGFloat { (titleText * 13 / 15).rounded() }
    /// The header above lyrics and devices: smaller, and limited to what fits it.
    var headerTitleText: CGFloat { min(titleText - 2, 15) }
    var headerArtistText: CGFloat { max(headerTitleText - 2, 10) }
    var lyricsText: CGFloat { CGFloat(lyricsTextSize) }
    /// Lyrics without timing are a list to read, so they're smaller.
    var plainLyricsText: CGFloat { (lyricsText * 13 / 18).rounded() }
}

/// Each shade of white is brighter when Increase Contrast is on in System Settings.
extension Color {
    private static func white(_ normal: Double, increased: Double) -> Color {
        .white.opacity(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? increased : normal)
    }

    /// Supporting text and inactive icons.
    static var secondaryOnBlack: Color { white(0.6, increased: 0.85) }
    static var disabledOnBlack: Color { white(0.35, increased: 0.5) }
    /// Tracks and discs.
    static var trackOnBlack: Color { white(0.15, increased: 0.35) }
    static var hoverOnBlack: Color { white(0.12, increased: 0.25) }

    /// Lyrics still to come.
    static var nextLyric: Color { white(0.5, increased: 0.8) }
    /// Lyrics already sung. 35% is only enough for bold text of 14 pt and up.
    static func sungLyric(size: CGFloat) -> Color {
        white(size >= 14 ? 0.35 : 0.47, increased: 0.65)
    }

    // Text in Settings and setup, dark enough for light windows and bright
    // enough for dark ones.
    static let goodNews = adaptive(light: NSColor(srgbRed: 0.05, green: 0.45, blue: 0.19, alpha: 1),
                                   dark: NSColor(srgbRed: 0.11, green: 0.73, blue: 0.33, alpha: 1))
    static let warning = adaptive(light: NSColor(srgbRed: 0.60, green: 0.29, blue: 0.0, alpha: 1),
                                  dark: NSColor(srgbRed: 1.0, green: 0.62, blue: 0.15, alpha: 1))

    private static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }
}
