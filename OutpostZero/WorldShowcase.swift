import SpriteKit
import UIKit

/// Shared physical staging for the hub. All coordinates are local; no save or
/// combat state lives here. The island is an irregular mesh, never a card crop.
enum WorldShowcase {
    static func polygon(_ points: [CGPoint], color: SKColor) -> SKShapeNode {
        let path = CGMutablePath()
        guard let first = points.first else { return SKShapeNode() }
        path.move(to: first)
        for point in points.dropFirst() { path.addLine(to: point) }
        path.closeSubpath()
        let node = SKShapeNode(path: path)
        node.fillColor = color
        node.strokeColor = .clear
        return node
    }

    static func island(world: Int, locked: Bool, width: CGFloat,
                       texture: (String) -> SKTexture?) -> SKNode {
        let root = SKNode()
        root.name = "worldDiorama"
        let palettes: [SKColor] = [
            SKColor(red: 0.32, green: 0.57, blue: 0.29, alpha: 1),
            SKColor(red: 0.27, green: 0.42, blue: 0.46, alpha: 1),
            SKColor(red: 0.42, green: 0.36, blue: 0.26, alpha: 1),
            SKColor(red: 0.43, green: 0.66, blue: 0.75, alpha: 1)]
        let tint = palettes[world % palettes.count]
        let outline: [CGPoint] = [CGPoint(x: -153,y: -8), CGPoint(x: -131,y: 40),
            CGPoint(x: -76,y: 66), CGPoint(x: -25,y: 58), CGPoint(x: 21,y: 81),
            CGPoint(x: 83,y: 62), CGPoint(x: 145,y: 25), CGPoint(x: 157,y: -12),
            CGPoint(x: 112,y: -52), CGPoint(x: 57,y: -72), CGPoint(x: 3,y: -63),
            CGPoint(x: -54,y: -76), CGPoint(x: -117,y: -48)]
        let shadow = SKSpriteNode(texture: ProductionPresentation.glow(.black.withAlphaComponent(0.6)))
        shadow.size = CGSize(width: 330, height: 100)
        shadow.position.y = -113
        shadow.zPosition = -3
        root.addChild(shadow)
        // Build 331: a floating world should read as a physical object suspended
        // in atmosphere. Three depth-separated light pools and drifting motes
        // add scale cues without placing another rectangular panel behind it.
        let underlight = SKSpriteNode(texture:ProductionPresentation.glow(
            tint.withAlphaComponent(0.34)))
        underlight.size = CGSize(width:280,height:115)
        underlight.position = CGPoint(x:0,y:-91)
        underlight.zPosition = -2.9
        root.addChild(underlight)
        if !locked {
            underlight.run(.repeatForever(.sequence([
                .group([.fadeAlpha(to:0.52,duration:2.1),
                        .scale(to:1.13,duration:2.1)]),
                .group([.fadeAlpha(to:1,duration:2.1),
                        .scale(to:1,duration:2.1)])
            ])))
        }
        for index in 0..<12 {
            let phase = CGFloat(index) * .pi * 2 / 12
            let x = cos(phase) * CGFloat(133 + index % 3 * 13)
            let y = sin(phase) * 44 - 18
            let mote = SKShapeNode(circleOfRadius:CGFloat(index % 3 + 1) * 0.9)
            mote.position = CGPoint(x:x,y:y)
            mote.fillColor = tint.withAlphaComponent(locked ? 0.14 : 0.66)
            mote.strokeColor = .clear
            mote.glowWidth = locked ? 0 : 2
            mote.zPosition = index.isMultiple(of:2) ? -1.2 : 4.5
            root.addChild(mote)
            if !locked {
                let travel = CGFloat(7 + index % 4 * 3)
                mote.run(.repeatForever(.sequence([
                    .group([.moveBy(x:CGFloat(index % 2 == 0 ? 5 : -5),
                                    y:travel,duration:1.8+Double(index%4)*0.3),
                            .fadeAlpha(to:0.25,duration:1.8+Double(index%4)*0.3)]),
                    .group([.moveBy(x:CGFloat(index % 2 == 0 ? -5 : 5),
                                    y:-travel,duration:1.8+Double(index%4)*0.3),
                            .fadeAlpha(to:1,duration:1.8+Double(index%4)*0.3)])
                ])))
            }
        }
        // Separate cliff facets expose the thickness of the floating landmass.
        for index in 0..<outline.count {
            let a = outline[index], b = outline[(index + 1) % outline.count]
            let drop = CGFloat(32 + index % 3 * 12)
            // Faceted rock follows the world's palette, with directional
            // lighting and a subtle lower seam rather than a flat black skirt.
            let shade = CGFloat(index % 4) * 0.028
            let facetTint = SKColor(
                red: 0.17 + shade + CGFloat(world % 3) * 0.018,
                green: 0.21 + shade + CGFloat(world % 2) * 0.016,
                blue: 0.22 + shade,
                alpha: 1)
            let facet = polygon([a,b,CGPoint(x:b.x * 0.82,y:b.y-drop),
                                 CGPoint(x:a.x * 0.82,y:a.y-drop-7)],
                                color: facetTint)
            facet.zPosition = -2
            root.addChild(facet)
            if index % 2 == 0 {
                let ledge = SKShapeNode()
                let edgePath = CGMutablePath()
                edgePath.move(to: a)
                edgePath.addLine(to: b)
                ledge.path = edgePath
                ledge.strokeColor = tint.withAlphaComponent(0.42)
                ledge.lineWidth = 2
                ledge.zPosition = -1.8
                root.addChild(ledge)
            }
        }
        let ground = polygon(outline, color: tint)
        root.addChild(ground)
        let toxicArt = world == WorldTwoCampaign.world ? texture(ToxicRoomOneMap.asset) : nil
        if let toxicArt {
            let surface = SKCropNode()
            surface.name = "toxicSelectorLandscape"
            surface.maskNode = polygon(outline, color: .white)
            let sprite = SKSpriteNode(texture: toxicArt)
            let art = toxicArt.size()
            let shape = ground.frame
            let scale = max(shape.width / art.width, shape.height / art.height)
            sprite.size = CGSize(width: art.width * scale, height: art.height * scale)
            sprite.position = CGPoint(x: shape.midX, y: shape.midY)
            surface.addChild(sprite)
            surface.zPosition = 0.1
            root.addChild(surface)
        }
        // Discrete raised terraces, not perspective applied to a rectangle.
        for i in 0..<3 where toxicArt == nil {
            let x = CGFloat(i - 1) * 92
            let shelf = polygon([CGPoint(x:x-37,y:20),CGPoint(x:x-12,y:39),
                CGPoint(x:x+34,y:25),CGPoint(x:x+27,y:11),CGPoint(x:x-11,y:4)],
                color: tint.withAlphaComponent(0.75))
            shelf.position.y = CGFloat(i % 2) * 16
            shelf.zPosition = 0.2
            root.addChild(shelf)
        }
        let shared: [(String, CGFloat, CGFloat, CGFloat)] =
            [("wall",-100,29,91),("boulder",-60,-36,64),("wall",94,27,104),
             ("crate",104,-32,50),("lantern",-26,52,60),("vegetation",-120,-16,55)]
        let prefix: String
        let props: [(String, CGFloat, CGFloat, CGFloat)]
        // Keys are stable faction IDs. Landscape filenames use display numbers.
        switch world {
        case 0:
            prefix = "world1_ruined_outpost_"
            props = [("vegetation",-114,23,92),("wall",-64,43,91),("vegetation",111,14,103),
                     ("boulder",87,-34,57),("debris",-82,-44,55),("lantern",62,37,63)]
        case 1:
            prefix = ""
            props = []
        case 2:
            prefix = "world4_prop_"
            props = [("rusted_tank",-100,29,91),("scrap_heap",-60,-36,64),("steel_barrier",94,27,104),
                     ("debris",104,-32,50),("pipe",-26,52,60),("broken_machine",-120,-16,55)]
        case 3:
            prefix = "world3_prop_"
            props = [("frozen_pillar",-100,29,91),("frozen_boulder",-60,-36,64),("ruin_wall",94,27,104),
                     ("wreckage",104,-32,50),("ice_crystal",-26,52,60),("snowbank",-120,-16,55)]
        default:
            let family = ["ruined_outpost", "swamp_basin", "toxic_caves", "boss_arena"][world % 4]
            prefix = "world1_\(family)_"
            props = shared
        }
        let terrainProps = props.compactMap { kind, x, y, height in
            texture(prefix + kind).map { (prefix + kind, x, y, height, $0) }
        }
        // A missing faction pack keeps the colored skyline without mixing
        // partially loaded resources or borrowing another world's scenery.
        for (asset,x,y,height,art) in terrainProps
            where world == 0 || world > 3 || terrainProps.count == props.count {
            let sprite = SKSpriteNode(texture: art)
            let ratio = art.size().width / max(1,art.size().height)
            sprite.size = CGSize(width: min(112,height*ratio),height: min(height,112/max(0.1,ratio)))
            sprite.anchorPoint = CGPoint(x:0.5,y:world == 0 || world > 3 ? WorldOneArtMetrics.groundAnchorY(for: asset) : 32.0/512.0)
            sprite.position = CGPoint(x:x,y:y)
            sprite.zPosition = 2 - y / 100
            root.addChild(sprite)
        }
        // Layered world-specific landmarks establish depth at actual phone scale.
        // Keep the portal approach clear and place the skyline behind the playable plateau.
        let skylineColors: [(SKColor, SKColor)] = [
            (SKColor(red:0.19,green:0.42,blue:0.30,alpha:1),
             SKColor(red:0.35,green:0.66,blue:0.42,alpha:1)),
            (SKColor(red:0.16,green:0.34,blue:0.38,alpha:1),
             SKColor(red:0.35,green:0.69,blue:0.64,alpha:1)),
            (SKColor(red:0.36,green:0.25,blue:0.23,alpha:1),
             SKColor(red:0.86,green:0.49,blue:0.25,alpha:1)),
            (SKColor(red:0.32,green:0.51,blue:0.63,alpha:1),
             SKColor(red:0.67,green:0.86,blue:0.96,alpha:1))
        ]
        let palette = skylineColors[world % skylineColors.count]
        for index in 0..<7 where toxicArt == nil {
            let x = CGFloat(index - 3) * 43 + CGFloat(index % 2) * 9
            let y: CGFloat = 23 + CGFloat((index * 11) % 23)
            let tall = CGFloat(18 + (index * 13) % 28)
            let landmark = polygon([
                CGPoint(x:x-11,y:y), CGPoint(x:x-8,y:y+tall*0.68),
                CGPoint(x:x,y:y+tall), CGPoint(x:x+8,y:y+tall*0.66),
                CGPoint(x:x+12,y:y)
            ], color: index.isMultiple(of: 2) ? palette.0 : palette.1)
            landmark.zPosition = 0.45 + CGFloat(index % 3) * 0.04
            root.addChild(landmark)
            let footShadow = SKShapeNode(ellipseOf: CGSize(width:29,height:9))
            footShadow.position = CGPoint(x:x,y:y-2)
            footShadow.fillColor = .black.withAlphaComponent(0.17)
            footShadow.strokeColor = .clear
            footShadow.zPosition = 0.43
            root.addChild(footShadow)
        }
        // Rim-light and small ground fragments give the floating island a clear silhouette.
        let rim = polygon(outline, color: .clear)
        rim.strokeColor = palette.1.withAlphaComponent(0.65)
        rim.lineWidth = 2.4
        rim.zPosition = 0.18
        root.addChild(rim)
        for index in 0..<13 where toxicArt == nil {
            let x = CGFloat((index * 67) % 260) - 130
            let y = CGFloat((index * 31) % 92) - 47
            let pebble = SKShapeNode(ellipseOf: CGSize(width:CGFloat(5+index%4*3),height:CGFloat(2+index%3*2)))
            pebble.fillColor = palette.1.withAlphaComponent(0.22)
            pebble.strokeColor = .clear
            pebble.position = CGPoint(x:x,y:y)
            pebble.zPosition = 0.21
            root.addChild(pebble)
        }
        // Build 331: biome-specific structures rather than identical silhouettes.
        // A skyline alone reads as decoration; recognizable landmarks give each world identity.
        let structures: [(CGFloat, CGFloat, CGFloat)] = [
            (-94, 39, 0.88), (91, 35, 1.12)
        ]
        for (x, y, factor) in structures where toxicArt == nil {
            let monument = SKNode()
            monument.position = CGPoint(x: x, y: y)
            monument.zPosition = 1.1
            root.addChild(monument)
            switch world % 4 {
            case 0:
                // Ruined forest watchtowers, split stone and overgrown crowns.
                let tower = polygon([
                    CGPoint(x:-14,y:0),CGPoint(x:-11,y:45*factor),
                    CGPoint(x:-4,y:51*factor),CGPoint(x:3,y:38*factor),
                    CGPoint(x:12,y:42*factor),CGPoint(x:15,y:0)
                ], color: SKColor(red:0.35,green:0.38,blue:0.32,alpha:1))
                monument.addChild(tower)
                let crown = SKShapeNode(ellipseOf: CGSize(width:42*factor,height:29*factor))
                crown.position.y = 43*factor
                crown.fillColor = SKColor(red:0.14,green:0.39,blue:0.23,alpha:1)
                crown.strokeColor = SKColor(red:0.40,green:0.65,blue:0.31,alpha:1)
                crown.lineWidth = 2
                monument.addChild(crown)
            case 1:
                // Scrapyard: stacked industrial wreckage with a lit antenna.
                let base = polygon([
                    CGPoint(x:-22,y:0),CGPoint(x:-18,y:24*factor),
                    CGPoint(x:8,y:32*factor),CGPoint(x:21,y:0)
                ], color: SKColor(red:0.30,green:0.39,blue:0.42,alpha:1))
                monument.addChild(base)
                let mast = SKShapeNode(rectOf: CGSize(width:5,height:56*factor))
                mast.position = CGPoint(x:5,y:39*factor)
                mast.fillColor = SKColor(red:0.64,green:0.73,blue:0.72,alpha:1)
                mast.strokeColor = .clear
                monument.addChild(mast)
                let beacon = SKShapeNode(circleOfRadius:5)
                beacon.position = CGPoint(x:5,y:69*factor)
                beacon.fillColor = .systemOrange
                beacon.glowWidth = 5
                monument.addChild(beacon)
            case 2:
                // Volcanic ruins: a cracked basalt obelisk with a hot seam.
                let rock = polygon([
                    CGPoint(x:-17,y:0),CGPoint(x:-13,y:36*factor),
                    CGPoint(x:0,y:65*factor),CGPoint(x:15,y:27*factor),
                    CGPoint(x:18,y:0)
                ], color: SKColor(red:0.23,green:0.24,blue:0.28,alpha:1))
                monument.addChild(rock)
                let fissure = SKShapeNode()
                let path = CGMutablePath()
                path.move(to:CGPoint(x:0,y:7))
                path.addLine(to:CGPoint(x:-3,y:24*factor))
                path.addLine(to:CGPoint(x:5,y:38*factor))
                fissure.path = path
                fissure.strokeColor = SKColor(red:1,green:0.43,blue:0.12,alpha:1)
                fissure.lineWidth = 3
                fissure.glowWidth = 4
                monument.addChild(fissure)
            default:
                // Frozen citadel: crystalline spires with cold edge highlights.
                for offset in [-12.0, 8.0] {
                    let crystal = polygon([
                        CGPoint(x:offset-11,y:0),CGPoint(x:offset-8,y:34*factor),
                        CGPoint(x:offset+2,y:65*factor),CGPoint(x:offset+12,y:0)
                    ], color: SKColor(red:0.45,green:0.77,blue:0.89,alpha:0.95))
                    crystal.strokeColor = SKColor(red:0.78,green:0.95,blue:1,alpha:1)
                    crystal.lineWidth = 1.5
                    monument.addChild(crystal)
                }
            }
        }
        // Home islands represent worlds, not room exits. No portal or portal
        // approach is rendered here; extraction portals remain in gameplay.
        if locked {
            // The silhouette is visible through drifting mist; no lock card.
            root.children.filter { $0 !== shadow }.forEach { $0.alpha *= 0.32 }
            for i in 0..<5 {
                let mist = SKSpriteNode(texture: ProductionPresentation.glow(SKColor(red:0.52,green:0.68,blue:0.77,alpha:0.85)))
                mist.size = CGSize(width:190,height:125)
                mist.position = CGPoint(x:CGFloat(i-2)*55,y:CGFloat(i%2)*45)
                mist.zPosition = 8
                root.addChild(mist)
                if !UIAccessibility.isReduceMotionEnabled {
                    mist.run(.repeatForever(.sequence([.moveBy(x:18,y:4,duration:3+Double(i)),.moveBy(x:-18,y:-4,duration:3+Double(i))])))
                }
            }
        }
        // A floating landmass should read as a living destination, not a static menu illustration.
        // The entire diorama breathes in place; world navigation remains owned by the scene.
        if !UIAccessibility.isReduceMotionEnabled {
            root.run(.repeatForever(.sequence([
                .moveBy(x: 0, y: 6, duration: 2.4),
                .moveBy(x: 0, y: -6, duration: 2.4)
            ])), withKey: "worldFloat")
        }
        root.setScale(width / 340)
        return root
    }

    static func hangar(width: CGFloat) -> SKNode {
        let root = SKNode()
        root.name = "pilotHangar"
        for side in [-1,1] {
            let x = CGFloat(side)*width*0.40
            let beam = polygon([CGPoint(x:x-12,y:-35),CGPoint(x:x-12,y:143),
                CGPoint(x:x+12,y:169),CGPoint(x:x+12,y:-35)],
                color: SKColor(red:0.08,green:0.15,blue:0.21,alpha:1))
            root.addChild(beam)
            let light = SKShapeNode(rectOf: CGSize(width:3,height:120),cornerRadius:1)
            light.position = CGPoint(x:x,y:62)
            light.fillColor = .systemCyan
            light.strokeColor = .clear
            light.glowWidth = 5
            root.addChild(light)
        }
        for i in (0..<3).reversed() {
            let deck = SKShapeNode(ellipseOf:CGSize(width:width*0.68-CGFloat(i)*17,height:52))
            deck.position.y = -39+CGFloat(i)*6
            deck.fillColor = SKColor(red:0.08+CGFloat(i)*0.035,green:0.17+CGFloat(i)*0.035,blue:0.23+CGFloat(i)*0.045,alpha:1)
            deck.strokeColor = i == 0 ? .systemCyan.withAlphaComponent(0.6) : .clear
            deck.lineWidth = 1.5
            root.addChild(deck)
        }
        return root
    }
}
