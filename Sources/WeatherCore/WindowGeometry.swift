import Foundation

/// A window rectangle in screen-local coordinates (positive y points down).
public struct WindowGeometry: Equatable, Sendable {
    public var id: UInt32
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var ownerProcessID: Int32?
    public var cornerRadius: Double

    public init(id: UInt32, x: Double, y: Double, width: Double, height: Double,
                ownerProcessID: Int32? = nil, cornerRadius: Double = 0) {
        self.id = id
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.ownerProcessID = ownerProcessID
        self.cornerRadius = cornerRadius.isFinite && width.isFinite && height.isFinite
            ? min(max(0, cornerRadius), max(0, min(width, height) / 2)) : 0
    }

    var valid: Bool {
        x.isFinite && y.isFinite && width.isFinite && height.isFinite
            && width > 0 && height > 0
            && (x + width).isFinite && (y + height).isFinite
    }

    fileprivate var radius: Double {
        cornerRadius.isFinite ? min(max(0, cornerRadius), min(width, height) / 2) : 0
    }
}

/// The same piecewise-linear upper edge is used by the pile, collision solver and occlusion mask.
struct UpperEdge {
    let width: Double
    let radius: Double
    let count: Int

    init(width: Double, radius: Double, count: Int? = nil) {
        self.width = width
        self.radius = radius.isFinite && width.isFinite ? min(radius, width / 2) : 0
        self.count = count ?? Self.sampleCount(width: width, radius: radius)
    }

    static func sampleCount(width: Double, radius: Double) -> Int {
        Int(min(2_047, max(1, ceil(width / (radius > 0 ? 2 : 6))))) + 1
    }

    func offset(at x: Double) -> Double {
        guard radius > 0, width > 0, count > 1, x.isFinite else { return 0 }
        let last = count - 1
        let position = min(max(x / width, 0), 1) * Double(last)
        let lower = Int(position)
        let spacing = width / Double(last)
        func sample(_ bin: Int) -> Double {
            let arc = 1 - Double(min(bin, last - bin)) * spacing / radius
            guard arc > 0 else { return 0 }
            return radius * (1 - sqrt(max(0, (1 - arc) * (1 + arc))))
        }
        let fraction = position - Double(lower)
        return sample(lower) * (1 - fraction) + sample(min(last, lower + 1)) * fraction
    }

    /// Only the rounded ends have interior vertices. The flat middle is one span.
    func addBreaks(origin: Double, within range: SurfaceSegment, to cuts: inout [Double]) {
        guard radius > 0 else { return }
        let last = count - 1
        let spacing = width / Double(last)
        let cornerBins = min(last, Int(ceil(radius / spacing)))
        for index in 0..<cornerBins {
            let x = Double(index + 1) * spacing
            for cut in [origin + x, origin + (width - x)] where cut > range.minX && cut < range.maxX {
                cuts.append(cut)
            }
        }
    }
}

private extension SurfaceSegment {
    /// The part of this span where a linearly interpolated value is positive.
    func positive(from a: Double, to b: Double, includingZero: Bool) -> SurfaceSegment? {
        let left = includingZero ? a >= 0 : a > 0
        let right = includingZero ? b >= 0 : b > 0
        if left == right { return left ? self : nil }
        let cross = minX + (maxX - minX) * (a / (a - b))
        return left ? .init(minX: minX, maxX: cross) : .init(minX: cross, maxX: maxX)
    }

    func intersecting(_ other: SurfaceSegment) -> SurfaceSegment? {
        let lower = max(minX, other.minX), upper = min(maxX, other.maxX)
        return lower < upper ? .init(minX: lower, maxX: upper) : nil
    }
}

/// Subtract the sorted covered ranges from a single visible interval.
private func exposed(_ interval: SurfaceSegment, excluding covered: [SurfaceSegment]) -> [SurfaceSegment] {
    var start = interval.minX
    var result: [SurfaceSegment] = []
    for cut in covered {
        if cut.minX >= interval.maxX || start >= interval.maxX { break }
        if start < cut.minX { result.append(.init(minX: start, maxX: cut.minX)) }
        start = max(start, cut.maxX)
    }
    if start < interval.maxX { result.append(.init(minX: start, maxX: interval.maxX)) }
    return result
}

private extension WindowGeometry {
    func coveredTop(of rear: WindowGeometry, edge: UpperEdge) -> [SurfaceSegment] {
        let overlap = SurfaceSegment(minX: max(0, x - rear.x), maxX: min(rear.width, x + width - rear.x))
        guard overlap.minX < overlap.maxX, y <= rear.y + edge.radius, y + height > rear.y else { return [] }
        // The full width of the foreground window is opaque between its corner arcs.
        if y + radius <= rear.y, y + height - radius > rear.y + edge.radius { return [overlap] }

        let front = UpperEdge(width: width, radius: radius)
        let origin = x - rear.x
        var cuts = [overlap.minX, overlap.maxX]
        edge.addBreaks(origin: 0, within: overlap, to: &cuts)
        front.addBreaks(origin: origin, within: overlap, to: &cuts)
        cuts.sort()
        // Between successive vertices all three contours are linear. Clip the rear
        // edge against the foreground's top (inclusive) and bottom (exclusive).
        func distances(_ x: Double) -> (top: Double, bottom: Double) {
            let rearY = (rear.y - y) + edge.offset(at: x)
            let inset = front.offset(at: x - origin)
            return (rearY - inset, (height - inset) - rearY)
        }
        var left = distances(cuts[0])
        var covered: [SurfaceSegment] = []
        for i in 1..<cuts.count where cuts[i] > cuts[i - 1] {
            let right = distances(cuts[i])
            let span = SurfaceSegment(minX: cuts[i - 1], maxX: cuts[i])
            if let above = span.positive(from: left.top, to: right.top, includingZero: true),
               let below = span.positive(from: left.bottom, to: right.bottom, includingZero: false),
               let part = above.intersecting(below) {
                covered.append(part)
            }
            left = right
        }
        return covered
    }
}

extension Surface {
    /// Trim only when an upper edge straddles a display boundary. Simulations can
    /// spawn particles above their display, so those off-screen spans must not catch them.
    mutating func clipEdge(toHeight height: Double) {
        let edge = UpperEdge(width: width, radius: cornerRadius)
        guard y < 0 || y + edge.radius >= height else { return }
        var cuts = [0.0, width]
        edge.addBreaks(origin: 0, within: .init(minX: 0, maxX: width), to: &cuts)
        cuts.sort()
        var outside: [SurfaceSegment] = []
        for i in 1..<cuts.count where cuts[i] > cuts[i - 1] {
            let span = SurfaceSegment(minX: cuts[i - 1], maxX: cuts[i])
            let left = y + edge.offset(at: span.minX), right = y + edge.offset(at: span.maxX)
            if let above = span.positive(from: -left, to: -right, includingZero: false) { outside.append(above) }
            if let below = span.positive(from: left - height, to: right - height, includingZero: true) { outside.append(below) }
        }
        outside.sort { $0.minX < $1.minX }
        segments = segments.flatMap { exposed($0, excluding: outside) }
    }
}

/// Finds exposed top-edge intervals from a front-to-back window list.
///
/// The returned intervals are local to each surface, while its origin remains
/// screen-local. Fully covered tops are retained with an empty interval list so
/// callers can preserve accumulation while another window temporarily covers it.
/// Rectangles use half-open bounds: a top exactly at another window's bottom is
/// exposed, while equal top edges are occluded by the frontmost window.
public func visibleTopSegments(for windows: [WindowGeometry]) -> [Surface] {
    visibleTopSegments(for: windows, topY: { $0.y })
}

func visibleTopSegments(for windows: [WindowGeometry], topY: (WindowGeometry) -> Double?) -> [Surface] {
    let validWindows = windows.filter(\.valid)
    return validWindows.enumerated().compactMap { index, original in
        guard let y = topY(original) else { return nil }
        var window = original
        window.y = y
        let interval = SurfaceSegment(minX: 0, maxX: window.width)
        let edge = UpperEdge(width: window.width, radius: window.radius)
        var visible = [interval]
        for front in validWindows[..<index] {
            let covered = front.coveredTop(of: window, edge: edge)
            if covered.isEmpty { continue }
            visible = visible.flatMap { exposed($0, excluding: covered) }
            if visible.isEmpty { break }
        }
        return Surface(id: window.id, x: window.x, y: window.y, width: window.width,
                       segments: visible, cornerRadius: window.radius)
    }
}
