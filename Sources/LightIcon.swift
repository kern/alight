import AppKit

/// Alight's mark: a key light on its stand. Rays when lit, outline when not,
/// and a dot beside the stand in Auto.
enum LightIcon {
    static func menuBar(isLit: Bool, isAuto: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            draw(isLit: isLit, isAuto: isAuto, color: .black)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Alight: \(isLit ? "on" : "off")\(isAuto ? ", automatic" : "")"
        return image
    }

    /// Draws in a 20 x 18 canvas.
    static func draw(isLit: Bool, isAuto: Bool, color: NSColor) {
        color.set()
        let panel = NSBezierPath(roundedRect: NSRect(x: 4.75, y: 6.25, width: 10.5, height: 7), xRadius: 2, yRadius: 2)
        panel.lineWidth = 1.5
        panel.stroke()
        if isLit { panel.fill() }

        let lines = NSBezierPath()
        func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
            lines.move(to: NSPoint(x: x1, y: y1))
            lines.line(to: NSPoint(x: x2, y: y2))
        }
        line(10, 6, 10, 1.75)
        line(7.25, 1.75, 12.75, 1.75)
        if isLit {
            line(10, 15.6, 10, 17.1)
            line(4.4, 15.2, 3.4, 16.3)
            line(15.6, 15.2, 16.6, 16.3)
            line(2.5, 9.75, 1, 9.75)
            line(17.5, 9.75, 19, 9.75)
        }
        lines.lineWidth = 1.5
        lines.lineCapStyle = .round
        lines.stroke()

        if isAuto { NSBezierPath(ovalIn: NSRect(x: 15.6, y: 1, width: 3.2, height: 3.2)).fill() }
    }
}
