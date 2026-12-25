//
//  WindowAccessor.swift
//  Studio
//

import AppKit
import SwiftUI

/// Fires a callback whenever the SwiftUI view's hosting NSWindow changes.
private struct WindowAccessorModifier: ViewModifier {
    let onChange: (NSWindow?) -> Void

    func body(content: Content) -> some View {
        content.background(WindowAccessorView(onChange: onChange))
    }
}

private struct WindowAccessorView: NSViewRepresentable {
    let onChange: (NSWindow?) -> Void

    func makeNSView(context: Context) -> WindowAccessorNSView {
        let view = WindowAccessorNSView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ nsView: WindowAccessorNSView, context: Context) {
        nsView.onChange = onChange
    }
}

private final class WindowAccessorNSView: NSView {
    var onChange: ((NSWindow?) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onChange?(window)
    }
}

extension View {
    /// Fires when this view's hosting NSWindow changes (attached or detached).
    func onWindowChange(_ onChange: @escaping (NSWindow?) -> Void) -> some View {
        modifier(WindowAccessorModifier(onChange: onChange))
    }
}
