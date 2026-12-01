import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Coordinates in source PNG units: (0,0) is top-left, (1,1) bottom-right.
struct AuthoredRoomGeometry {
    let frame: CGRect

    static func make(textureSize: CGSize, inside bounds: CGRect) -> Self? {
        guard [textureSize.width, textureSize.height, bounds.minX, bounds.minY,
               bounds.width, bounds.height].allSatisfy({ $0.isFinite }),
              textureSize.width > 0, textureSize.height > 0,
              bounds.width > 0, bounds.height > 0 else { return nil }
        let scale = min(bounds.width / textureSize.width, bounds.height / textureSize.height)
        let width = textureSize.width * scale
        let height = textureSize.height * scale
        return Self(frame: CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2,
                                  width: width, height: height))
    }

    /// Presentation only: keep the same traced world coordinates while filling
    /// the playable viewport vertically. Only the explicit QA overview fits all art.
    func camera(viewport: CGRect, pilot: CGPoint, overview: Bool, referenceHeight: CGFloat? = nil) -> (scale: CGFloat, offset: CGPoint) {
        let zoom = overview ? min(viewport.height / frame.height, viewport.width / frame.width) :
            viewport.height / (referenceHeight ?? frame.height)
        let x = frame.width * zoom <= viewport.width
            ? viewport.midX - frame.midX * zoom
            : min(max(viewport.midX - pilot.x * zoom, viewport.maxX - frame.maxX * zoom),
                  viewport.minX - frame.minX * zoom)
        let y = frame.height * zoom <= viewport.height
            ? viewport.midY - frame.midY * zoom
            : min(max(viewport.midY - pilot.y * zoom, viewport.maxY - frame.maxY * zoom),
                  viewport.minY - frame.minY * zoom)
        return (zoom, CGPoint(x: x, y: y))
    }

    func worldPoint(_ uv: CGPoint) -> CGPoint {
        CGPoint(x: frame.minX + uv.x * frame.width, y: frame.maxY - uv.y * frame.height)
    }

    func imagePoint(_ world: CGPoint) -> CGPoint {
        CGPoint(x: (world.x - frame.minX) / frame.width,
                y: (frame.maxY - world.y) / frame.height)
    }

    func polygon(_ vertices: [CGPoint]) -> (frame: CGRect, outline: [CGPoint])? {
        guard vertices.count >= 3, vertices.allSatisfy({
            $0.x.isFinite && $0.y.isFinite && (0...1).contains($0.x) && (0...1).contains($0.y)
        }) else { return nil }
        let points = vertices.map { worldPoint($0) }
        guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max(),
              maxX > minX, maxY > minY else { return nil }
        let bounds = CGRect(x: minX, y: minY, width: maxX-minX, height: maxY-minY)
        let outline = points.map {
            CGPoint(x: ($0.x-bounds.midX)/bounds.width, y: ($0.y-bounds.midY)/bounds.height)
        }
        let area = outline.indices.reduce(CGFloat(0)) { sum, i in
            let a = outline[i], b = outline[(i + 1) % outline.count]
            return sum + a.x*b.y - a.y*b.x
        }
        guard abs(area) > 0.000001 else { return nil }
        return (bounds, outline)
    }
}
