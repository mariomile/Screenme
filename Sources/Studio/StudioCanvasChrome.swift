//
//  StudioCanvasChrome.swift
//  Studio
//

import SwiftUI

struct CropResolutionBadge: View {
    let size: CGSize

    var body: some View {
        Text("\(Int(size.width)) × \(Int(size.height)) px")
            .font(.dsNumeric)
            .foregroundStyle(Palette.secondaryLabel)
            .contentTransition(.numericText())
            .padding(.horizontal, 12)
            .frame(height: GlassMetrics.buttonSize)
            .fixedSize()
            .glassEffect(.regular, in: .capsule)
            .help("Crop size")
    }
}

struct AnnotationEditorWorkspaceBackground: View {
    /// The ground under the dots. Studio passes the inspector's grouped
    /// ground so its preview and panels share one surface.
    var fill: Color = Palette.workspace
    private let dotSpacing: CGFloat = 18
    private let dotRadius: CGFloat = 1.15

    var body: some View {
        ZStack {
            // A flat, fully desaturated gray rather than a system material -
            // vibrancy materials pick up a bluish cast from the accent color
            // and whatever's behind the window, which reads as tinted rather
            // than neutral.
            Rectangle()
                .fill(fill)

            Canvas { context, size in
                var path = Path()
                let offset = dotSpacing / 2

                stride(from: offset, through: size.width, by: dotSpacing).forEach { x in
                    stride(from: offset, through: size.height, by: dotSpacing).forEach { y in
                        path.addEllipse(in: CGRect(
                            x: x - dotRadius,
                            y: y - dotRadius,
                            width: dotRadius * 2,
                            height: dotRadius * 2
                        ))
                    }
                }

                context.fill(path, with: .color(Color.secondary.opacity(0.14)))
            }
            .allowsHitTesting(false)
        }
    }
}
