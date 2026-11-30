import SpriteKit

/// One image and one transform: author coordinates are normalized from the
/// PNG's top-left; SpriteKit coordinates are bottom-left. Never stretch or
/// independently transform a collision outline.
struct AuthoredRoomLandscape {
    let asset: String
    let frame: CGRect

    static func make(asset: String, textureSize: CGSize, inside bounds: CGRect) -> Self? {
        guard textureSize.width.isFinite, textureSize.height.isFinite,
              textureSize.width > 0, textureSize.height > 0,
              bounds.width > 0, bounds.height > 0 else { return nil }
        let scale = min(bounds.width / textureSize.width, bounds.height / textureSize.height)
        let width = textureSize.width * scale
        let height = textureSize.height * scale
        return Self(asset: asset, frame: CGRect(x: bounds.midX - width / 2,
            y: bounds.midY - height / 2, width: width, height: height))
    }

    func worldPoint(_ uv: CGPoint) -> CGPoint {
        CGPoint(x: frame.minX + uv.x * frame.width,
                y: frame.maxY - uv.y * frame.height)
    }

    /// Converts a traced PNG outline into the existing Patch local units.
    /// No collision data is inferred from a missing/unreviewed image.
    func patch(kind: TerrainHazards.Kind, vertices: [CGPoint]) -> TerrainHazards.Patch? {
        guard vertices.count >= 3, vertices.allSatisfy({
            $0.x.isFinite && $0.y.isFinite && (0...1).contains($0.x) && (0...1).contains($0.y)
        }) else { return nil }
        let points = vertices.map { worldPoint($0) }
        guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max(),
              maxX > minX, maxY > minY else { return nil }
        let bounds = CGRect(x: minX, y: minY, width: maxX-minX, height: maxY-minY)
        let outline = points.map {
            CGPoint(x: ($0.x-bounds.midX)/bounds.width,
                    y: ($0.y-bounds.midY)/bounds.height)
        }
        return TerrainHazards.Patch(kind: kind, frame: bounds, outline: outline)
    }

    func makeNode(texture: SKTexture) -> SKSpriteNode {
        let node = SKSpriteNode(texture: texture)
        node.name = "authoredRoomLandscape"
        node.size = frame.size
        node.position = CGPoint(x: frame.midX, y: frame.midY)
        return node
    }
}
