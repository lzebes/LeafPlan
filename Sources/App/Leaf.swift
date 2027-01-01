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

    static func stem(in rect: CGRect) -> Path {
        placed(Path { p in
            p.move(to: CGPoint(x: 0.53, y: 0.99))
            p.addQuadCurve(to: base, control: CGPoint(x: 0.53, y: 0.89))
        }, in: rect)
    }

    /// The midrib as a filled shape: as wide as the stem where they meet, tapering to nothing near the tip.
    static func rib(in rect: CGRect, width: CGFloat) -> Path {
        func point(_ t: CGFloat, _ side: CGFloat) -> CGPoint {
            let u = 1 - t
            func mix(_ k: KeyPath<CGPoint, CGFloat>) -> (at: CGFloat, slope: CGFloat) {
                let (a, b, c, d) = (base[keyPath: k], ribA[keyPath: k], ribB[keyPath: k], tip[keyPath: k])
                return (u * u * u * a + 3 * u * u * t * b + 3 * u * t * t * c + t * t * t * d,
                        3 * u * u * (b - a) + 6 * u * t * (c - b) + 3 * t * t * (d - c))
            }
            let x = mix(\.x), y = mix(\.y), length = hypot(x.slope, y.slope)
            let half = width / 2 * (1 - t / 0.94) * side
            return CGPoint(x: x.at - y.slope / length * half, y: y.at + x.slope / length * half)
        }
        let steps = (0...24).map { CGFloat($0) / 24 * 0.94 }
        return placed(Path { p in
            p.addLines(steps.map { point($0, 1) } + steps.reversed().map { point($0, -1) })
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
