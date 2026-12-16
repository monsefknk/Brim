import CoreGraphics
import Foundation

/// The outline of a notch-shaped panel: flat top that flares into the screen edge, straight sides,
/// rounded bottom corners. Used both to draw it and to trace progress along its lower edge.
/// Coordinates are SwiftUI-style (origin top-left, y down) inside `rect`.
public struct NotchOutline: Sendable {
    public var rect: CGRect
    /// The outward flare where the panel meets the top of the screen.
    public var flare: CGFloat
    /// The radius of the bottom corners.
    public var corner: CGFloat

    public init(rect: CGRect, flare: CGFloat, corner: CGFloat) {
        self.rect = rect
        self.flare = min(flare, rect.width / 4)
        self.corner = min(corner, rect.height / 2, (rect.width - 2 * self.flare) / 2)
    }

    /// The visible edge, as a polyline: left flare → down the left side → around the bottom → up the
    /// right side → right flare. `segments` points per curved part.
    public func edge(segments: Int = 12) -> [CGPoint] {
        let f = flare, r = corner, minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
        var pts: [CGPoint] = []
        // Left flare: a quarter curve from the screen edge into the side wall.
        pts += arc(center: CGPoint(x: minX, y: minY + f), radius: f, from: -.pi / 2, to: 0, n: segments)
        // Bottom-left corner.
        pts += arc(center: CGPoint(x: minX + f + r, y: maxY - r), radius: r, from: .pi, to: .pi / 2, n: segments)
        // Bottom-right corner.
        pts += arc(center: CGPoint(x: maxX - f - r, y: maxY - r), radius: r, from: .pi / 2, to: 0, n: segments)
        // Right flare.
        pts += arc(center: CGPoint(x: maxX, y: minY + f), radius: f, from: .pi, to: 1.5 * .pi, n: segments)
        return pts
    }

    /// Total length of the visible edge.
    public var length: CGFloat { Self.length(edge()) }

    /// The part of the edge from the start up to `fraction` of its length (0…1), for a progress trace.
    public func trace(_ fraction: Double) -> [CGPoint] {
        let pts = edge(), total = Self.length(pts)
        guard fraction > 0 else { return [pts[0]] }
        var target = total * CGFloat(max(0, min(1, fraction)))
        var out = [pts[0]]
        for (a, b) in zip(pts, pts.dropFirst()) {
            let d = hypot(b.x - a.x, b.y - a.y)
            if target <= d {
                let t = d > 0 ? target / d : 0
                out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
                return out
            }
            target -= d
            out.append(b)
        }
        return out
    }

    static func length(_ pts: [CGPoint]) -> CGFloat {
        zip(pts, pts.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }

    private func arc(center: CGPoint, radius: CGFloat, from a0: Double, to a1: Double, n: Int) -> [CGPoint] {
        (0...n).map { i in
            let a = a0 + (a1 - a0) * Double(i) / Double(n)
            return CGPoint(x: center.x + radius * cos(a), y: center.y + radius * sin(a))
        }
    }
}
