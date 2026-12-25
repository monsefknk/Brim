import CoreGraphics

/// The two places in the open notch where files can be let go.
public enum DropSpot: String, Equatable, Sendable {
    case shelf, airDrop

    /// How much of the width the Shelf gets. Files come in at the notch, in the middle, so the
    /// middle belongs to the Shelf and AirDrop takes a clear move to the right.
    public static let shelfShare: CGFloat = 0.62

    public static func at(_ x: CGFloat, in span: ClosedRange<CGFloat>) -> DropSpot {
        x > span.lowerBound + (span.upperBound - span.lowerBound) * shelfShare ? .airDrop : .shelf
    }
}
