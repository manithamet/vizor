//
//  Theme.swift
//  Vizor
//
//  The text sizes and shades of white from DESIGN.md, so every view uses the
//  same few.
//

import SwiftUI

enum TextSize {
    static let lyric: CGFloat = 18
    static let title: CGFloat = 15
    static let body: CGFloat = 13
    /// The closed notch, and the artist under a 13 pt title.
    static let small: CGFloat = 11
    static let time: CGFloat = 10
}

extension Color {
    /// Supporting text and inactive icons.
    static let secondaryOnBlack = Color.white.opacity(0.6)
    static let disabledOnBlack = Color.white.opacity(0.35)
    /// Tracks and discs.
    static let trackOnBlack = Color.white.opacity(0.15)
    static let hoverOnBlack = Color.white.opacity(0.12)
}
