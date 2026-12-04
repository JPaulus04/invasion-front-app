import Accelerate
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
        28: .init(openingLead: 0),     // Center opening combat; enable contour treatment
        29: .init(openingLead: -0.16), // Containment machinery
    ]

    // Only the three expanded survival floors receive this texture treatment.
    // Preserve the previously accepted tactical-room artwork and settings.
    func cameraLead(pilot: CGPoint, entry: CGPoint, visibleWidth: CGFloat) -> CGFloat {
        let distance = hypot(pilot.x - entry.x, pilot.y - entry.y)
        let weight = max(0, 1 - distance / max(1, visibleWidth * 0.62))
        // Ease out landmark framing smoothly as combat moves away from entry.
        let eased = weight * weight * (3 - 2 * weight)
        return openingLead * eased
    }

    /// Sharpen existing source edges on the CPU at load time. This keeps
    /// the room transition independent of a cold Core Image GPU pipeline.
    static func survivalTexture(from image: UIImage) -> SKTexture {
        guard let pixels = image.cgImage else { return SKTexture(image: image) }
        let width = pixels.width, height = pixels.height
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        func makeContext() -> CGContext? {
            CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                      bytesPerRow: 0, space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
        guard let source = makeContext(), let destination = makeContext() else {
            return SKTexture(image: image)
        }
        source.draw(pixels, in: CGRect(x: 0, y: 0, width: width, height: height))
        var input = vImage_Buffer(data: source.data, height: vImagePixelCount(height),
                                  width: vImagePixelCount(width), rowBytes: source.bytesPerRow)
        var output = vImage_Buffer(data: destination.data, height: vImagePixelCount(height),
                                   width: vImagePixelCount(width), rowBytes: destination.bytesPerRow)
        // Unit-sum cross kernel preserves flat colors. Extend the outer
        // source pixels so the polygon perimeter gains no artificial border.
        let kernel: [Int16] = [0, -2, 0, -2, 20, -2, 0, -2, 0]
        let status = vImageConvolve_ARGB8888(&input, &output, nil, 0, 0,
                                             kernel, 3, 3, 12, nil, vImage_Flags(kvImageEdgeExtend))
        guard status == kvImageNoError, let sharpened = destination.makeImage() else {
            return SKTexture(image: image)
        }
        return SKTexture(cgImage: sharpened)
    }

    // A thin contour follows the animated transparency, including attack and
    // hit frames. Interior art colors come directly from the existing sprite.
    static let enemyContour = SKShader(source: """
        void main() {
            vec2 uv = v_tex_coord;
            vec2 dx = vec2(0.008, 0.0);
            vec2 dy = vec2(0.0, 0.008);
            float left = texture2D(u_texture, uv - dx).a;
            float right = texture2D(u_texture, uv + dx).a;
            float top = texture2D(u_texture, uv + dy).a;
            float bottom = texture2D(u_texture, uv - dy).a;
            float coverage = max(max(left, right), max(top, bottom));
            vec4 painted = SKDefaultShading();
            float alpha = texture2D(u_texture, uv).a;
            float inner = min(min(left, right), min(top, bottom));
            float edge = max(coverage - alpha, 0.0) * v_color_mix.a;
            // Reinforce the inner silhouette even when the sprite quad has
            // little transparent padding. Preserve the interior illustration.
            float rim = clamp(alpha - inner, 0.0, 1.0);
            painted.rgb *= 1.0 - 0.48 * rim;
            gl_FragColor = painted + vec4(vec3(0.025, 0.018, 0.012) * edge, edge);
        }
        """)
}
