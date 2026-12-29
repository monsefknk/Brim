import CoreGraphics

/// Where the notch is and how big Brim's surfaces are, from public screen metrics only.
/// Coordinates are AppKit screen coordinates (origin bottom-left, y up).
public struct NotchGeometry: Equatable, Sendable {
    public var screen: CGRect
    /// The hardware notch, or a menu-bar-height pill at the top centre on screens without one.
    public var closed: CGRect
    public var hasHardwareNotch: Bool

    public static let openSize = CGSize(width: 620, height: 212)
    /// The bar of tabs that floats below the open panel.
    public static let dockHeight: CGFloat = 36, dockGap: CGFloat = 8
    /// Room around the open panel for its shadow. Without it the shadow ends in a hard edge.
    public static let shadowRoom = CGSize(width: 36, height: 44)
    /// Extra margin around the closed notch that still counts as "hovering", so it's easy to hit.
    public static let hoverMargin: CGFloat = 8

    /// - Parameters:
    ///   - safeAreaTop: `NSScreen.safeAreaInsets.top` (0 on screens without a notch).
    ///   - leftArea / rightArea: widths of `auxiliaryTopLeftArea` / `auxiliaryTopRightArea`, if any.
    ///   - menuBarHeight: `frame.maxY - visibleFrame.maxY`.
    public init(screen: CGRect, safeAreaTop: CGFloat, leftArea: CGFloat?, rightArea: CGFloat?, menuBarHeight: CGFloat) {
        self.screen = screen
        if safeAreaTop > 0, let l = leftArea, let r = rightArea {
            let width = screen.width - l - r
            closed = CGRect(x: screen.minX + l, y: screen.maxY - safeAreaTop, width: width, height: safeAreaTop)
            hasHardwareNotch = true
        } else {
            let h = max(menuBarHeight, 24), w: CGFloat = 180
            closed = CGRect(x: screen.midX - w / 2, y: screen.maxY - h, width: w, height: h)
            hasHardwareNotch = false
        }
    }

    /// The expanded panel, hanging from the top edge and centred on the notch, kept on screen.
    public var open: CGRect {
        let s = Self.openSize
        var x = closed.midX - s.width / 2
        x = min(max(x, screen.minX), screen.maxX - s.width)
        return CGRect(x: x, y: screen.maxY - s.height, width: s.width, height: s.height)
    }

    /// The open panel together with the tabs below it, and the gap the pointer crosses between them.
    public var reach: CGRect {
        let down = Self.dockHeight + Self.dockGap
        return CGRect(x: open.minX, y: open.minY - down, width: open.width, height: open.height + down)
    }

    /// The window: the open panel, its tabs and their shadow. It ignores the mouse except where `isHot` says.
    public var window: CGRect {
        let o = reach, room = Self.shadowRoom
        return CGRect(x: o.minX - room.width, y: o.minY - room.height, width: o.width + 2 * room.width, height: o.height + room.height)
    }

    /// Whether a mouse position should open (or keep open) the notch.
    public func isHot(_ p: CGPoint, isOpen: Bool) -> Bool {
        let zone = isOpen ? reach : closed.insetBy(dx: -Self.hoverMargin, dy: -Self.hoverMargin)
        // Points above the screen top (cursor pinned to the edge) count as inside horizontally.
        return p.x >= zone.minX && p.x <= zone.maxX && p.y >= zone.minY && p.y <= screen.maxY + 1
    }

    /// The always-listening area over the closed notch (with the hover margin), up to the screen top.
    public var hotZone: CGRect {
        let z = closed.insetBy(dx: -Self.hoverMargin, dy: -Self.hoverMargin)
        return CGRect(x: z.minX, y: z.minY, width: z.width, height: screen.maxY - z.minY)
    }

    /// Width available beside the notch for a peek, on each side ("wings").
    public static let wingWidth: CGFloat = 76
    public var peekRect: CGRect { closed.insetBy(dx: -Self.wingWidth, dy: 0) }
}
