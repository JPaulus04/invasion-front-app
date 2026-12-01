import CoreImage
import SpriteKit
import UIKit

/// Optional treatment for floors identified in the gameplay-scale review.
struct ToxicRoomPresentation {
    /// Fraction of the viewport towards the room's opening landmark.
    let openingLead: CGFloat

    static let refinement: [Int: Self] = [
        4: .init(openingLead: 0.12),   // Containment wall
        5: .init(openingLead: 0.12),   // Branching runoff
        8: .init(openingLead: -0.20),  // Storefronts
        11: .init(openingLead: -0.12), // Road approach
        13: .init(openingLead: 0.18),  // Laboratory vats
        15: .init(openingLead: -0.20), // Scrap and excavation rig
        16: .init(openingLead: -0.18), // Garden island
        17: .init(openingLead: -0.16), // Canyon bank
        20: .init(openingLead: 0),     // Keep the nest and Hydra centered
        21: .init(openingLead: -0.18), // Excavator
        23: .init(openingLead: -0.18), // Reservoir
        24: .init(openingLead: -0.20), // Rail cars
        25: .init(openingLead: 0.16),  // Treatment tanks
        29: .init(openingLead: -0.16), // Containment machinery
    ]

    func cameraLead(pilot: CGPoint, entry: CGPoint, visibleWidth: CGFloat) -> CGFloat {
        let distance = hypot(pilot.x - entry.x, pilot.y - entry.y)
        let weight = max(0, 1 - distance / max(1, visibleWidth * 0.62))
        return openingLead * weight
    }

    private static let imageContext = CIContext(options: [.cacheIntermediates: false])

    /// Recover existing edge detail once on load. The source and runtime
    /// extent remain identical, so geometry and GPU texture size stay fixed.
    static func survivalTexture(from image: UIImage) -> SKTexture {
        guard let pixels = image.cgImage else { return SKTexture(image: image) }
        let source = CIImage(cgImage: pixels)
        let sharpened = source.clampedToExtent().applyingFilter("CISharpenLuminance",
            parameters: [kCIInputSharpnessKey: 0.58])
            .cropped(to: source.extent)
        guard let rendered = imageContext.createCGImage(sharpened, from: source.extent) else {
            return SKTexture(image: image)
        }
        return SKTexture(cgImage: rendered)
    }

    // A thin contour follows the animated transparency, including attack and
    // hit frames. Interior art colors come directly from the existing sprite.
    static let enemyContour = SKShader(source: """
        void main() {
            vec2 uv = v_tex_coord;
            vec2 dx = vec2(0.005, 0.0);
            vec2 dy = vec2(0.0, 0.005);
            float coverage = max(
                max(texture2D(u_texture, uv + dx).a, texture2D(u_texture, uv - dx).a),
                max(texture2D(u_texture, uv + dy).a, texture2D(u_texture, uv - dy).a));
            vec4 painted = SKDefaultShading();
            float edge = max(coverage - texture2D(u_texture, uv).a, 0.0) * v_color_mix.a;
            gl_FragColor = painted + vec4(vec3(0.025, 0.018, 0.012) * edge, edge);
        }
        """)
}
