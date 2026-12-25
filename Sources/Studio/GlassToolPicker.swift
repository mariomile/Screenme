//
//  GlassToolPicker.swift
//  Screendrop
//
//  The tools of an editor as bare glyphs in glass capsules, with one bead of
//  clear, accent-tinted glass on the tool in hand. The bead slides from tool
//  to tool, across the capsules too. Studio and the screenshot editor share
//  it.
//

import SwiftUI

protocol GlassTool: Hashable, Identifiable {
    var title: String { get }
    var systemImage: String { get }
    /// What hovering it says.
    var help: String { get }
    /// Stands a little apart from the tool before it.
    var startsGroup: Bool { get }
}

extension GlassTool {
    var help: String { title }
    var startsGroup: Bool { false }
}
