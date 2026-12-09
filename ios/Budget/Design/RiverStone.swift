import SwiftUI

/// A smooth, slightly uneven oval, like a river stone.
struct RiverStone: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, x = rect.minX, y = rect.minY
        var path = Path()
        path.move(to: CGPoint(x: x + w * 0.52, y: y))
        path.addCurve(to: CGPoint(x: x + w, y: y + h * 0.48),
                      control1: CGPoint(x: x + w * 0.82, y: y), control2: CGPoint(x: x + w, y: y + h * 0.2))
        path.addCurve(to: CGPoint(x: x + w * 0.46, y: y + h),
                      control1: CGPoint(x: x + w, y: y + h * 0.8), control2: CGPoint(x: x + w * 0.76, y: y + h))
        path.addCurve(to: CGPoint(x: x, y: y + h * 0.54),
                      control1: CGPoint(x: x + w * 0.16, y: y + h), control2: CGPoint(x: x, y: y + h * 0.82))
        path.addCurve(to: CGPoint(x: x + w * 0.52, y: y),
                      control1: CGPoint(x: x, y: y + h * 0.22), control2: CGPoint(x: x + w * 0.22, y: y))
        path.closeSubpath()
        return path
    }
}
