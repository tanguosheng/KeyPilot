import AppKit

final class RadialOverlayView: NSView {
    var items: [RadialAppItem] = [] {
        didSet {
            hoveredIndex = nil
            if items != oldValue {
                var updatedCache: [String: NSImage] = [:]
                icons = items.map { item in
                    if let cached = iconCache[item.appPath] {
                        updatedCache[item.appPath] = cached
                        return cached
                    }
                    let icon = NSWorkspace.shared.icon(forFile: item.appPath)
                    icon.size = NSSize(width: 128, height: 128)
                    updatedCache[item.appPath] = icon
                    return icon
                }
                iconCache = updatedCache
            }
            needsDisplay = true
        }
    }
    var outerRadius: CGFloat = 130
    var innerRadius: CGFloat = 42
    var baseIconSize: CGFloat = 58
    var runningIndices: Set<Int> = [] {
        didSet {
            if oldValue != runningIndices {
                needsDisplay = true
            }
        }
    }
    var onSelectApp: ((RadialAppItem) -> Void)?
    var onDismiss: (() -> Void)?

    private var icons: [NSImage] = []
    private var iconCache: [String: NSImage] = [:]
    private var hoveredIndex: Int? {
        didSet {
            if oldValue != hoveredIndex {
                needsDisplay = true
                if hoveredIndex != nil {
                    NSCursor.pointingHand.set()
                } else {
                    NSCursor.arrow.set()
                }
            }
        }
    }
    private var trackingAreaRef: NSTrackingArea?

    override var isOpaque: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    func updateHover(forWindowPoint windowPoint: NSPoint) {
        let local = convert(windowPoint, from: nil)
        hoveredIndex = sectorIndex(at: local)
    }

    func hoveredItemAtCurrentMouseLocation() -> RadialAppItem? {
        if let window = window {
            let screenPoint = NSEvent.mouseLocation
            let windowPoint = window.convertPoint(fromScreen: screenPoint)
            let local = convert(windowPoint, from: nil)
            if let index = sectorIndex(at: local), items.indices.contains(index) {
                return items[index]
            }
            return nil
        }
        if let index = hoveredIndex, items.indices.contains(index) {
            return items[index]
        }
        return nil
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        hoveredIndex = sectorIndex(at: point)
    }

    override func mouseExited(with event: NSEvent) {
        hoveredIndex = nil
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let index = sectorIndex(at: point), items.indices.contains(index) {
            onSelectApp?(items[index])
        } else {
            onDismiss?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onDismiss?()
    }

    private func sectorIndex(at point: NSPoint) -> Int? {
        guard !items.isEmpty else { return nil }
        let center = NSPoint(x: bounds.midX, y: bounds.midY)
        let dx = point.x - center.x
        let dy = point.y - center.y
        let distance = hypot(dx, dy)
        guard distance >= innerRadius && distance <= outerRadius else {
            return nil
        }
        if items.count == 1 {
            return 0
        }
        // Clockwise angle starting from 12 o'clock (+Y axis in AppKit coordinates).
        var angle = atan2(dx, dy)
        if angle < 0 {
            angle += 2 * .pi
        }
        let sectorAngle = (2 * .pi) / CGFloat(items.count)
        let shifted = (angle + sectorAngle / 2).truncatingRemainder(dividingBy: 2 * .pi)
        return Int(floor(shifted / sectorAngle)) % items.count
    }

    private func runningDotStyle(isHovered: Bool) -> (fill: CGColor, shadow: CGColor?) {
        if let srgb = AppSettings.radialBackgroundColor.usingColorSpace(.sRGB) {
            let luminance = 0.2126 * srgb.redComponent
                + 0.7152 * srgb.greenComponent
                + 0.0722 * srgb.blueComponent
            if srgb.alphaComponent > 0.5 && luminance > 0.72 {
                return (
                    NSColor.black.withAlphaComponent(isHovered ? 0.82 : 0.62).cgColor,
                    nil
                )
            }
        }
        return (
            NSColor.white.withAlphaComponent(isHovered ? 0.96 : 0.84).cgColor,
            NSColor.black.withAlphaComponent(0.32).cgColor
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let count = items.count

        // Clip to the exact smooth donut ring so fills never bleed past the glass edge.
        let ringPath = CGMutablePath()
        ringPath.addArc(center: center, radius: outerRadius, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
        ringPath.addArc(center: center, radius: innerRadius, startAngle: 2 * .pi, endAngle: 0, clockwise: true)
        ringPath.closeSubpath()

        // Subtle tint over the frosted glass using the configured color.
        ctx.saveGState()
        ctx.addPath(ringPath)
        ctx.setFillColor(AppSettings.radialBackgroundColor.cgColor)
        ctx.fillPath(using: .evenOdd)
        ctx.restoreGState()

        // Soft translucent hover highlight without any hard divider or border lines.
        if let idx = hoveredIndex, count > 0 {
            let wedge = CGMutablePath()
            if count == 1 {
                wedge.addArc(center: center, radius: outerRadius, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
                wedge.addArc(center: center, radius: innerRadius, startAngle: 2 * .pi, endAngle: 0, clockwise: true)
                wedge.closeSubpath()
            } else {
                let sectorAngle = (2 * .pi) / CGFloat(count)
                let cwStart = CGFloat(idx) * sectorAngle - sectorAngle / 2
                let cwEnd = cwStart + sectorAngle
                let cgStart = .pi / 2 - cwStart
                let cgEnd = .pi / 2 - cwEnd

                wedge.addArc(center: center, radius: outerRadius, startAngle: cgStart, endAngle: cgEnd, clockwise: true)
                wedge.addArc(center: center, radius: innerRadius, startAngle: cgEnd, endAngle: cgStart, clockwise: false)
                wedge.closeSubpath()
            }

            ctx.saveGState()
            ctx.addPath(wedge)
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.16).cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        }

        // Draw large, easy-to-click app icons close to the cursor.
        if count > 0 {
            let iconMidRadius = (innerRadius + outerRadius) / 2
            let sectorAngle = (2 * .pi) / CGFloat(count)
            for i in 0..<count {
                let cwMid = count == 1 ? 0 : CGFloat(i) * sectorAngle
                let iconCenter = CGPoint(
                    x: center.x + sin(cwMid) * iconMidRadius,
                    y: center.y + cos(cwMid) * iconMidRadius
                )
                let isHovered = (hoveredIndex == i)
                let size = isHovered ? baseIconSize * 1.14 : baseIconSize
                let rect = NSRect(x: iconCenter.x - size / 2,
                                  y: iconCenter.y - size / 2,
                                  width: size,
                                  height: size)
                if isHovered {
                    ctx.saveGState()
                    ctx.setShadow(offset: CGSize(width: 0, height: -2),
                                  blur: 10,
                                  color: NSColor.black.withAlphaComponent(0.32).cgColor)
                    icons[i].draw(in: rect)
                    ctx.restoreGState()
                } else {
                    icons[i].draw(in: rect)
                }

                if runningIndices.contains(i) {
                    let dotRect = RadialLayout.runningDotRect(
                        iconCenter: iconCenter,
                        iconSize: size,
                        baseIconSize: baseIconSize,
                        innerRadius: innerRadius,
                        outerRadius: outerRadius
                    )
                    let dotStyle = runningDotStyle(isHovered: isHovered)
                    ctx.saveGState()
                    if let shadow = dotStyle.shadow {
                        ctx.setShadow(offset: CGSize(width: 0, height: -0.5),
                                      blur: 2.5,
                                      color: shadow)
                    }
                    ctx.setFillColor(dotStyle.fill)
                    ctx.fillEllipse(in: dotRect)
                    ctx.restoreGState()
                }
            }
        }
    }
}
