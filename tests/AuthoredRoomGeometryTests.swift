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
            // Actual presentation must cover the viewport even at either pan
            // limit. This catches the former 0.85 cap and extra vertical offset.
            let view = CGRect(x: 0, y: 0, width: size.width, height: size.height)
            for uv in [CGPoint.zero, CGPoint(x: 0.5, y: 0.5), CGPoint(x: 1, y: 1)] {
                let camera = g.camera(viewport: view, pilot: g.worldPoint(uv), overview: false)
                let visible = CGRect(x: g.frame.minX * camera.scale + camera.offset.x,
                                     y: g.frame.minY * camera.scale + camera.offset.y,
                                     width: g.frame.width * camera.scale,
                                     height: g.frame.height * camera.scale)
                precondition(visible.insetBy(dx: -0.00001, dy: -0.00001).contains(view))
                near(visible.minY, view.minY); near(visible.maxY, view.maxY)
            }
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
        let wide = AuthoredRoomGeometry(frame: CGRect(x: 0, y: 0, width: 1200, height: 675))
        let view = CGRect(x: 0, y: 0, width: 393, height: 730)
        let pilot = CGPoint(x: 600, y: 250)
        for lead in [-0.2, 0.2] {
            let camera = wide.camera(viewport: view, pilot: pilot, overview: false,
                                     horizontalLead: lead)
            near(camera.scale, view.height / wide.frame.height)
            near(pilot.x * camera.scale + camera.offset.x, view.midX - view.width * lead)
            for edge in [wide.frame.minX, wide.frame.maxX] {
                let clamped = wide.camera(viewport: view, pilot: CGPoint(x: edge, y: 250),
                                          overview: false, horizontalLead: lead)
                precondition(clamped.offset.x <= view.minX)
                precondition(wide.frame.maxX * clamped.scale + clamped.offset.x >= view.maxX - 0.00001)
            }
        }
        // Full-screen coverage and the wider survival camera must hold at
        // both pan limits, including the landscape's corners.
        for size in sizes {
            let viewport = CGRect(origin: .zero, size: size)
            let height: CGFloat = 675 * 2.42
            let survival = AuthoredRoomGeometry(frame: CGRect(x: 0, y: 0, width: height * 16 / 9, height: height))
            for x in [CGFloat(0), 0.5, 1] {
                for y in [CGFloat(0), 0.5, 1] {
                    for lead in [CGFloat(-0.2), 0, 0.2] {
                        let camera = survival.camera(viewport: viewport,
                            pilot: survival.worldPoint(CGPoint(x: x, y: y)),
                            overview: false, referenceHeight: 675 * 1.60, horizontalLead: lead)
                        let rendered = CGRect(x: survival.frame.minX * camera.scale + camera.offset.x,
                            y: survival.frame.minY * camera.scale + camera.offset.y,
                            width: survival.frame.width * camera.scale,
                            height: survival.frame.height * camera.scale)
                        precondition(rendered.minX <= viewport.minX + 0.00001 &&
                                     rendered.minY <= viewport.minY + 0.00001 &&
                                     rendered.maxX >= viewport.maxX - 0.00001 &&
                                     rendered.maxY >= viewport.maxY - 0.00001)
                        near(viewport.height / camera.scale, 675 * 1.60)
                    }
                }
            }
        }
        let corridor = AuthoredTerrainSegment(a: .zero, b: CGPoint(x: 10, y: 0))
        precondition(corridor.isWithin(0, of: .init(a: CGPoint(x: 5, y: -2), b: CGPoint(x: 5, y: 2))))
        precondition(corridor.isWithin(2, of: .init(a: CGPoint(x: 5, y: 2), b: CGPoint(x: 15, y: 2))))
        precondition(!corridor.isWithin(1.9, of: .init(a: CGPoint(x: 5, y: 2), b: CGPoint(x: 15, y: 2))))
        precondition(!corridor.isWithin(2, of: .init(a: CGPoint(x: 12, y: 2), b: CGPoint(x: 15, y: 2))))
        print("Authored geometry passed: four viewport sizes, aspect ratio, origin, round-trip, concave polygon mapping, invalid inputs.")
    }
}
