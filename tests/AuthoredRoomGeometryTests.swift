import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

@main struct AuthoredRoomGeometryTests {
    static func main() {
        func near(_ a: CGFloat, _ b: CGFloat) { precondition(abs(a-b) < 0.00001) }
        let source = CGSize(width: 1448, height: 1086)
        let sizes = [CGSize(width: 320, height: 600), CGSize(width: 393, height: 852),
                     CGSize(width: 430, height: 932), CGSize(width: 768, height: 1024)]
        // Synthetic test vertices, not the actual Room 1 collision map.
        let vertices = [CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.6, y: 0.1),
                        CGPoint(x: 0.4, y: 0.3), CGPoint(x: 0.6, y: 0.5),
                        CGPoint(x: 0.1, y: 0.5)]
        for size in sizes {
            let bounds = CGRect(x: 18, y: 45, width: size.width, height: size.height)
            let g = AuthoredRoomGeometry.make(textureSize: source, inside: bounds)!
            near(g.frame.width/g.frame.height, source.width/source.height)
            near(g.frame.midX, bounds.midX); near(g.frame.midY, bounds.midY)
            precondition(bounds.insetBy(dx: -0.00001, dy: -0.00001).contains(g.frame))
            let top = g.worldPoint(.zero), bottom = g.worldPoint(CGPoint(x: 1,y: 1))
            near(top.x, g.frame.minX); near(top.y, g.frame.maxY)
            near(bottom.x, g.frame.maxX); near(bottom.y, g.frame.minY)
            let poly = g.polygon(vertices)!
            for (uv, local) in zip(vertices, poly.outline) {
                let mapped = g.worldPoint(uv)
                let reconstructed = CGPoint(x: poly.frame.midX + local.x*poly.frame.width,
                                            y: poly.frame.midY + local.y*poly.frame.height)
                near(mapped.x, reconstructed.x); near(mapped.y, reconstructed.y)
                let back = g.imagePoint(reconstructed)
                near(back.x, uv.x); near(back.y, uv.y)
            }
            precondition(g.polygon([.zero, CGPoint(x: 0.5,y: 0.5), CGPoint(x: 1,y: 1)]) == nil)
            precondition(g.polygon([.zero, CGPoint(x: 1.1,y: 0), CGPoint(x: 1,y: 1)]) == nil)
            precondition(g.polygon([.zero, CGPoint(x: 0,y: 1)]) == nil)
        }
        precondition(AuthoredRoomGeometry.make(textureSize: .zero, inside: CGRect(x: 0,y: 0,width: 100,height: 100)) == nil)
        print("Authored geometry passed: four viewport sizes, aspect ratio, origin, round-trip, concave polygon mapping, invalid inputs.")
    }
}
