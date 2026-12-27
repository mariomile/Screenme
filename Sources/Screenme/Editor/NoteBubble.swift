import AppKit

/// The notes for an agent, shown beside their marks while editing. They are not part of the picture.
@MainActor
enum NoteBubble {
    private static let widest: CGFloat = 220
    private static let padding = CGSize(width: 10, height: 7)

    static func draw(_ annotations: [Annotation], viewport: Viewport, dark: Bool) {
        for a in annotations {
            let note = a.note.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !note.isEmpty else { continue }
            draw(note, beside: viewport.toView(a.bounds(unit: viewport.unit)), in: viewport.free, dark: dark)
        }
    }

    private static func draw(_ note: String, beside mark: CGRect, in view: CGRect, dark: Bool) {
        let ink = dark ? NSColor.white : .black
        let text = NSMutableAttributedString(string: "Note for AI\n", attributes: [
            .font: NSFont.systemFont(ofSize: 10, weight: .semibold), .foregroundColor: ink.withAlphaComponent(0.55),
        ])
        text.append(NSAttributedString(string: note, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: ink.withAlphaComponent(0.88)]))
        let size = text.boundingRect(with: CGSize(width: widest, height: 120), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]).size
        var box = CGRect(x: mark.maxX + 8, y: mark.maxY - 4, width: ceil(size.width) + 2 * padding.width, height: ceil(size.height) + 2 * padding.height)
        box.origin.x = max(view.minX + 8, min(box.minX, view.maxX - box.width - 8))
        box.origin.y = max(view.minY + 8, min(box.minY, view.maxY - box.height - 8))

        let shape = NSBezierPath(roundedRect: box, xRadius: Radius.thumbnail, yRadius: Radius.thumbnail)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = .black.withAlphaComponent(0.25)
        shadow.shadowBlurRadius = 10
        shadow.shadowOffset = CGSize(width: 0, height: -3)
        shadow.set()
        NSColor(Palette.panel).setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        ink.withAlphaComponent(0.12).setStroke()
        shape.lineWidth = 0.5
        shape.stroke()
        text.draw(with: box.insetBy(dx: padding.width, dy: padding.height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}
