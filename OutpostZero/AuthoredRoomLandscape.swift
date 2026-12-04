import SpriteKit

/// Rendering and collision consume the same independently tested transform.
struct AuthoredRoomLandscape {
    let asset: String
    let geometry: AuthoredRoomGeometry
    var frame: CGRect { geometry.frame }

    static func make(asset: String, textureSize: CGSize, inside bounds: CGRect) -> Self? {
        guard let geometry = AuthoredRoomGeometry.make(textureSize: textureSize, inside: bounds)
        else { return nil }
        return Self(asset: asset, geometry: geometry)
    }

    func worldPoint(_ uv: CGPoint) -> CGPoint { geometry.worldPoint(uv) }

    /// Converts a traced PNG outline into the existing Patch local units.
    /// No collision data is inferred from a missing/unreviewed image.
    func patch(kind: TerrainHazards.Kind, vertices: [CGPoint]) -> TerrainHazards.Patch? {
        guard let mapped = geometry.polygon(vertices) else { return nil }
        return TerrainHazards.Patch(kind: kind, frame: mapped.frame, outline: mapped.outline)
    }

    func makeNode(texture: SKTexture) -> SKSpriteNode {
        let node = SKSpriteNode(texture: texture)
        node.name = "authoredRoomLandscape"
        node.size = frame.size
        node.position = CGPoint(x: frame.midX, y: frame.midY)
        return node
    }
}
