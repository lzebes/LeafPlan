import SwiftUI

/// The LeafPlan leaf, drawn in a unit square: stem at the lower left, tip at the upper right.
/// The icon, the menu bar item and the timers all use this one shape.
enum Leaf {
    private static let base = CGPoint(x: 0.5, y: 0.80), tip = CGPoint(x: 0.53, y: 0.0)
    private static let ribA = CGPoint(x: 0.45, y: 0.56), ribB = CGPoint(x: 0.53, y: 0.30)

    private static func placed(_ path: Path, in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        return path.applying(
            CGAffineTransform(translationX: rect.midX, y: rect.midY)
                .scaledBy(x: side, y: side)
                .rotated(by: 38 * .pi / 180)
                .translatedBy(x: -0.5, y: -0.48))
    }

    static func blade(in rect: CGRect) -> Path {
        placed(Path { p in
            p.move(to: base)
            p.addCurve(to: tip, control1: CGPoint(x: 0.06, y: 0.72), control2: CGPoint(x: 0.10, y: 0.24))
            p.addCurve(to: base, control1: CGPoint(x: 0.92, y: 0.22), control2: CGPoint(x: 0.96, y: 0.70))
        }, in: rect)
    }

    /// The half of the blade on the lower right of the midrib, for a two-tone leaf.
    static func shadedHalf(in rect: CGRect) -> Path {
        placed(Path { p in
            p.move(to: base)
            p.addCurve(to: tip, control1: ribA, control2: ribB)
            p.addCurve(to: base, control1: CGPoint(x: 0.92, y: 0.22), control2: CGPoint(x: 0.96, y: 0.70))
        }, in: rect)
    }

    /// A point on the line that runs from the end of the stem (-1) through the base of the blade (0) to the tip (1),
    /// and its direction there. Both halves share one direction at the base, so the line never bends sharply.
    private static func spine(_ s: CGFloat) -> (at: CGPoint, slope: CGVector) {
        if s < 0 {
            let t = -s, u = 1 - t, bend = CGPoint(x: base.x + (base.x - ribA.x) * 0.4, y: base.y + (base.y - ribA.y) * 0.4)
            let end = CGPoint(x: 0.555, y: 0.985)
            func mix(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat) -> (CGFloat, CGFloat) {
                (u * u * a + 2 * u * t * b + t * t * c, -2 * u * (b - a) - 2 * t * (c - b))
            }
            let x = mix(base.x, bend.x, end.x), y = mix(base.y, bend.y, end.y)
            return (CGPoint(x: x.0, y: y.0), CGVector(dx: x.1, dy: y.1))
        }
        let t = s, u = 1 - t
        func mix(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> (CGFloat, CGFloat) {
            (u * u * u * a + 3 * u * u * t * b + 3 * u * t * t * c + t * t * t * d,
             3 * u * u * (b - a) + 6 * u * t * (c - b) + 3 * t * t * (d - c))
        }
        let x = mix(base.x, ribA.x, ribB.x, tip.x), y = mix(base.y, ribA.y, ribB.y, tip.y)
        return (CGPoint(x: x.0, y: y.0), CGVector(dx: x.1, dy: y.1))
    }

    static func spinePoint(_ s: CGFloat, in rect: CGRect) -> CGPoint {
        placed(Path { $0.move(to: spine(s).at); $0.addLine(to: spine(s).at) }, in: rect).currentPoint ?? .zero
    }

    /// Stem and midrib as one filled shape that narrows steadily from the end of the stem to nothing near the tip.
    /// Start at 0 for the midrib alone.
    static func midrib(in rect: CGRect, width: CGFloat, from start: CGFloat = -1) -> Path {
        let last: CGFloat = 0.94
        func half(_ s: CGFloat) -> CGFloat {
            // The stem is about a fifth of the whole length.
            let along = s < 0 ? (s + 1) * 0.2 : 0.2 + s / last * 0.8
            return width / 2 * (1 - along)
        }
        func point(_ s: CGFloat, _ side: CGFloat) -> CGPoint {
            let (at, slope) = spine(s), length = hypot(slope.dx, slope.dy), h = half(s) * side
            return CGPoint(x: at.x - slope.dy / length * h, y: at.y + slope.dx / length * h)
        }
        let steps = (0...48).map { start + (last - start) * CGFloat($0) / 48 }
        // A rounded end for the stem, as part of the same outline.
        let (end, slope) = spine(start), heading = atan2(slope.dy, slope.dx)
        let cap: [CGPoint] = start < 0 ? (1...11).map {
            let angle = heading - .pi / 2 - .pi * CGFloat($0) / 12
            return CGPoint(x: end.x + cos(angle) * half(start), y: end.y + sin(angle) * half(start))
        } : []
        return placed(Path { p in
            p.addLines(steps.map { point($0, 1) } + steps.reversed().map { point($0, -1) } + cap)
            p.closeSubpath()
        }, in: rect)
    }

    static func veins(in rect: CGRect) -> Path {
        placed(Path { p in
            for (y, x, w) in [(0.66, 0.483, 0.20), (0.50, 0.487, 0.22), (0.34, 0.503, 0.17)] as [(CGFloat, CGFloat, CGFloat)] {
                for side in [-1, 1] as [CGFloat] {
                    p.move(to: CGPoint(x: x, y: y))
                    p.addQuadCurve(to: CGPoint(x: x + side * w, y: y - 0.13),
                                   control: CGPoint(x: x + side * w * 0.6, y: y - 0.02))
                }
            }
        }, in: rect)
    }
}
