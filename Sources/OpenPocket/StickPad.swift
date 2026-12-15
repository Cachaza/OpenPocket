import SwiftUI

/// A stationary AppKit tracking surface. Drawing the thumb never moves the
/// event target, publishes a pose, or waits for the next USB poll.
struct StickPad: NSViewRepresentable {
    let changed: (CGPoint) -> Void
    let ended: () -> Void
    func makeNSView(context: Context) -> StickSurface { StickSurface() }
    func updateNSView(_ view: StickSurface, context: Context) {
        view.changed = changed
        view.ended = ended
        view.enabled = context.environment.isEnabled
    }
    static func dismantleNSView(_ view: StickSurface, coordinator: ()) { view.cancel() }
}

final class StickSurface: NSView {
    var changed: (CGPoint) -> Void = { _ in }
    var ended: () -> Void = {}
    var enabled = true { didSet { if !enabled { cancel() } } }
    private var anchor: CGPoint?
    private(set) var vector = CGPoint.zero
    private var radius: CGFloat { min(bounds.width, bounds.height) / 4 }
    private var center: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }

    override func viewWillMove(toWindow window: NSWindow?) {
        cancel()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(self, selector: #selector(cancel),
                                                   name: NSWindow.didResignKeyNotification, object: window)
        }
        super.viewWillMove(toWindow: window)
    }
    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard enabled, hypot(local.x - center.x, local.y - center.y) <= radius else { return }
        begin(at: event.locationInWindow)
    }
    override func mouseDragged(with event: NSEvent) { drag(to: event.locationInWindow) }
    override func mouseUp(with event: NSEvent) { cancel() }

    func begin(at point: CGPoint) {
        guard enabled else { return }
        anchor = point
        needsDisplay = true
    }
    func drag(to point: CGPoint) {
        guard let anchor, radius > 0 else { return }
        // Give the pointer the full track radius for fine positioning. The
        // thumb travels one radius so it stays within the ring. Ignore drift
        // within the one-point outline on either axis and ease in quadratically.
        let reach = radius * 2
        let dx = point.x - anchor.x, dy = point.y - anchor.y
        let x = abs(dx) <= 1 ? 0 : dx
        let y = abs(dy) <= 1 ? 0 : dy
        let scale = max(reach, hypot(x, y))
        let next = CGPoint(x: x / scale, y: y / scale)
        guard next != vector else { return }
        vector = next
        needsDisplay = true
        let speed = hypot(next.x, next.y)
        if speed == 0 { ended() }
        else { changed(CGPoint(x: next.x * speed, y: next.y * speed)) }
    }
    @objc func cancel() {
        guard anchor != nil else { return }
        anchor = nil
        vector = .zero
        needsDisplay = true
        ended()
    }
    override func draw(_ dirtyRect: NSRect) {
        let thumb = CGRect(x: center.x + radius * (vector.x - 1), y: center.y + radius * (vector.y - 1),
                           width: radius * 2, height: radius * 2)
        let path = NSBezierPath(ovalIn: thumb.insetBy(dx: 0.5, dy: 0.5))
        let accent = NSColor(StudioLayout.accent)
        (anchor == nil ? NSColor(StudioLayout.surface) : accent).setFill()
        path.fill()
        NSColor.secondaryLabelColor.setStroke()
        path.stroke()
        let config = NSImage.SymbolConfiguration(textStyle: .title2)
            .applying(.init(paletteColors: [anchor == nil ? accent : .black]))
        if let icon = NSImage(systemSymbolName: "arrow.up.and.down.and.arrow.left.and.right", accessibilityDescription: nil)?
            .withSymbolConfiguration(config) {
            icon.draw(at: CGPoint(x: thumb.midX - icon.size.width / 2, y: thumb.midY - icon.size.height / 2),
                      from: .zero, operation: .sourceOver, fraction: 1)
        }
    }
}
