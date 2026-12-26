//
//  Theme.swift
//  Vizor
//
//  The text sizes and shades of white from DESIGN.md, so every view uses the
//  same few.
//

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

extension Color {
    /// Supporting text and inactive icons.
    static let secondaryOnBlack = Color.white.opacity(0.6)
    static let disabledOnBlack = Color.white.opacity(0.35)
    /// Tracks and discs.
    static let trackOnBlack = Color.white.opacity(0.15)
    static let hoverOnBlack = Color.white.opacity(0.12)
}
