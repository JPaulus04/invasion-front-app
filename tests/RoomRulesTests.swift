import Foundation
import CoreGraphics

@main
struct RoomRulesTests {
    static func main() {
        for size in [CGSize(width: 320, height: 568), CGSize(width: 393, height: 852), CGSize(width: 768, height: 1024)] {
            let room = RoomRules.bounds(for: size)
            let startOffset = CampaignCamera.offset(for: RoomRules.entryPoint(for: size), viewportSize: size)
            let endOffset = CampaignCamera.offset(for: CGPoint(x: room.midX, y: room.maxY - 65), viewportSize: size)
            precondition(startOffset.y > endOffset.y, "Camera must reveal the north wall during traversal")
            var previous = startOffset.y
            for step in 0...100 {
                let p = CGPoint(x: room.midX, y: room.minY + room.height * CGFloat(step) / 100)
                let offset = CampaignCamera.offset(for: p, viewportSize: size)
                precondition(offset.y <= previous + 0.01, "Northbound camera must not reverse direction")
                let screen = CGPoint(x: p.x + offset.x, y: p.y + offset.y)
                precondition(abs((screen.y - offset.y) - p.y) < 0.001)
                previous = offset.y
            }
            // Build 335: the same world-to-screen scale across every encounter,
            // with the full tactical room and north portal below safe-area HUD.
            for safeTop: CGFloat in [0, 44, 62] {
                let safeBottom: CGFloat = 34
                let viewport = WorldOneFraming.viewport(size: size, safeTop: safeTop, safeBottom: safeBottom)
                let zoom = WorldOneFraming.scale(size: size, safeTop: safeTop, safeBottom: safeBottom)
                let first = WorldOneFraming.offset(pilot: RoomRules.entryPoint(for: size), room: room,
                    size: size, safeTop: safeTop, safeBottom: safeBottom)
                for step in 0...20 {
                    let pilot = CGPoint(x: room.midX, y: room.minY + room.height * CGFloat(step) / 20)
                    let offset = WorldOneFraming.offset(pilot: pilot, room: room,
                        size: size, safeTop: safeTop, safeBottom: safeBottom)
                    precondition(abs(offset.y - first.y) < 0.001, "Fitted tactical framing must not drift")
                    let portalTop = (room.maxY - 14 + 128) * zoom + offset.y
                    precondition(portalTop <= viewport.maxY, "Portal must not overlap HUD at any pilot position")
                    let feet = (room.minY + 25 - 44) * zoom + offset.y
                    precondition(feet >= viewport.minY, "Entry health bar must remain visible")
                }
                let expanded = ArenaLayout.bounds(for: size)
                let frame = WorldOneFraming.worldFrame(room: expanded)
                let combatCap = WorldOneFraming.combatScale(proposed: 1, size: size,
                    safeTop: safeTop, safeBottom: safeBottom)
                let requiredCoverage = max(viewport.width / frame.width, viewport.height / frame.height)
                precondition(zoom <= max(combatCap, requiredCoverage) + 0.001,
                             "Zoom must not exceed the firing-range target except for terrain coverage")
                for fx: CGFloat in [0, 0.5, 1] {
                    for fy: CGFloat in [0, 0.5, 1] {
                        let pilot = CGPoint(x: expanded.minX + expanded.width * fx,
                                            y: expanded.minY + expanded.height * fy)
                        let offset = WorldOneFraming.offset(pilot: pilot, room: expanded,
                            size: size, safeTop: safeTop, safeBottom: safeBottom)
                        let visible = WorldOneFraming.visibleWorldRect(offset: offset, size: size,
                            safeTop: safeTop, safeBottom: safeBottom)
                        precondition(WorldOneFraming.worldFrame(room: expanded).insetBy(dx: -0.01, dy: -0.01).contains(visible),
                                     "Survival follow must never reveal uncovered terrain")
                    }
                }
            }
            let entry = RoomRules.entryPoint(for: size)
            precondition(room.contains(entry), "Entry must be inside room")
            precondition(entry.y < room.midY, "Every new room starts at the bottom")
            let gate = CGPoint(x: room.midX, y: room.maxY - 24)
            precondition(room.contains(gate), "Exit must be reachable")
            precondition(hypot(entry.x - gate.x, entry.y - gate.y) > 49, "Entry cannot immediately trigger exit")
            precondition(!RoomRules.enteredGate(pilot: entry, gate: gate),
                         "New room must not auto-advance from entry")
            precondition(!RoomRules.enteredGate(
                pilot: CGPoint(x: gate.x, y: gate.y - 36), gate: gate),
                         "Approaching the gate is not entering it")
            precondition(!RoomRules.enteredGate(
                pilot: CGPoint(x: gate.x + 44, y: gate.y), gate: gate),
                         "Passing beside the door cannot advance")
            precondition(RoomRules.enteredGate(
                pilot: CGPoint(x: gate.x, y: gate.y - 8), gate: gate),
                         "Stepping into the doorway must advance")
            precondition(RoomRules.enteredGate(
                pilot: CGPoint(x: gate.x + 30, y: gate.y + 10), gate: gate),
                         "A diagonal approach inside portal bounds must advance")
            for pilot in [entry, CGPoint(x: room.midX, y: room.midY), gate] {
                for radius in [CGFloat(14), 17, 23, 26, 37] {
                    let candidateSets: [[CGPoint]] = [[], [CGPoint(x: 0.5, y: 0.5)], [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1)]]
                    for samples in candidateSets {
                        let point = RoomRules.spawnPoint(in: room, radius: radius, pilot: pilot, candidates: samples)
                        precondition(point.x - radius >= room.minX && point.x + radius <= room.maxX)
                        precondition(point.y - radius >= room.minY && point.y + radius + 12 <= room.maxY)
                        precondition(hypot(point.x - pilot.x, point.y - pilot.y) >= radius + 75,
                                     "Spawns must be separated from the player, including fallback")
                    }
                }
            }
            let clamped = RoomRules.clamp(CGPoint(x: -100, y: 10000), to: room)
            precondition(clamped.x == room.minX && clamped.y == room.maxY)
        }
        // Expanded survival arenas must fill the entire visible world region
        // even when the camera hits every side. The 20-room camera remains
        // unchanged and UI overlays do not move with the arena node.
        for screen in [CGSize(width: 320, height: 568),
                       CGSize(width: 390, height: 844),
                       CGSize(width: 768, height: 1024)] {
            let regular = RoomRules.bounds(for: screen)
            let world = ArenaLayout.bounds(for: screen)
            precondition(world.width >= regular.width * 1.7)
            precondition(world.height >= regular.height * 1.6)
            let samples = [
                CGPoint(x: world.minX + 15, y: world.minY + 15),
                CGPoint(x: world.midX, y: world.midY),
                CGPoint(x: world.maxX - 15, y: world.maxY - 15),
                CGPoint(x: world.minX + 15, y: world.maxY - 15),
                CGPoint(x: world.maxX - 15, y: world.minY + 15)
            ]
            for pilot in samples {
                let offset = ArenaLayout.offset(for: pilot, viewportSize: screen)
                let visible = ArenaLayout.visibleWorldRect(
                    at: offset, viewportSize: screen)
                precondition(world.contains(visible),
                             "Camera must never reveal outside the battlefield")
                precondition(visible.contains(pilot),
                             "Pilot must remain inside camera view")
                for fraction in 0...10 {
                    let next = ArenaLayout.follow(
                        current: .zero, target: offset,
                        frameDelta: Double(fraction) / 600)
                    precondition(abs(next.x) <= abs(offset.x) + 0.001 &&
                                 abs(next.y) <= abs(offset.y) + 0.001,
                                 "Camera smoothing must not overshoot")
                }
            }
            let west = ArenaLayout.offset(
                for: CGPoint(x: world.minX, y: world.midY), viewportSize: screen)
            let east = ArenaLayout.offset(
                for: CGPoint(x: world.maxX, y: world.midY), viewportSize: screen)
            precondition(west.x > east.x,
                         "Camera must track from west to east")
        }
        // Terrain does not change World 1 until balancing is validated.
        let reference = RoomRules.bounds(for: CGSize(width: 393, height: 852))
        let entry = RoomRules.entryPoint(for: CGSize(width: 393, height: 852))
        let exit = CGPoint(x: reference.midX, y: reference.maxY - 24)
        precondition(TerrainHazards.patches(world: 0, room: 18, bounds: reference).isEmpty)
        for room in 1...20 {
            let hazards = TerrainHazards.patches(world: 2, room: room, bounds: reference)
            precondition(hazards.count == 3)
            precondition(!hazards.contains { $0.kind == .acid })
            precondition(!hazards.contains { $0.contains(entry, margin: 16) })
            precondition(!hazards.contains { $0.contains(exit, margin: 16) })
            // Entire center lane remains unobstructed, not just two endpoints.
            for fraction in 0...20 {
                let point = CGPoint(x: reference.midX,
                    y: reference.minY + reference.height * CGFloat(fraction) / 20)
                precondition(!hazards.contains { $0.contains(point, margin: 14) },
                             "Every room requires a guaranteed escape corridor")
            }
            let water = hazards[0]
            let submerged = CGPoint(x: water.frame.midX, y: water.frame.midY)
            // A target across the flood should produce an accessible waypoint,
        // not a request to walk directly through an impassable lake.
        let leftSide = CGPoint(x: hazards[0].frame.minX + 7,
                               y: hazards[0].frame.midY)
        let drySide = CGPoint(x: reference.midX,
                              y: hazards[0].frame.midY)
        let waypoint = TerrainHazards.navigationTarget(
            from: leftSide, toward: drySide, patches: hazards,
            bounds: reference, radius: 10)
        precondition(waypoint != drySide)
        precondition(!TerrainHazards.blocksMovement(
            waypoint, patches: hazards, radius: 10))
        precondition(waypoint.y > hazards[0].frame.maxY ||
                     waypoint.y < hazards[0].frame.minY)
        precondition(TerrainHazards.blocksMovement(submerged, patches: hazards))
            precondition(!TerrainHazards.blocksMovement(entry, patches: hazards))
            precondition(!TerrainHazards.spawnAllowed(submerged, radius: 15, patches: hazards),
                         "Enemies cannot spawn inside impassable floodwater")
            let rubble = hazards[2]
            let center = CGPoint(x: rubble.frame.midX, y: rubble.frame.midY)
            precondition(TerrainHazards.hitsObstacle(center, patches: hazards))
            precondition(TerrainHazards.resolveMovement(
                from: entry, to: center, patches: hazards) != center,
                "Blocked terrain must stop movement")
        }
        // Flooded sections span substantial room depth. Impassable collision
        // and the visible polygon must match on every playable device.
        let patches = TerrainHazards.patches(world: 2, room: 12, bounds: reference)
        let watery = patches[0]
        precondition(watery.frame.height <= reference.height * 0.25,
                     "Flooded terrain must remain a localized tactical obstacle")
        precondition(watery.outline.count >= 10)
        let poolCorner = CGPoint(x: watery.frame.maxX - 2, y: watery.frame.maxY - 2)
        precondition(!watery.contains(poolCorner))
        precondition(!TerrainHazards.blocksMovement(poolCorner, patches: patches, radius: 0))
        for i in 0...24 {
            for j in 0...24 {
                let sampled = CGPoint(x: watery.frame.minX + watery.frame.width * CGFloat(i) / 24,
                                      y: watery.frame.minY + watery.frame.height * CGFloat(j) / 24)
                let local = CGPoint(x: sampled.x - watery.frame.midX,
                                    y: sampled.y - watery.frame.midY)
                precondition(watery.contains(sampled) == watery.outlinePath().contains(local),
                             "Visible shoreline and movement boundary must coincide")
            }
        }
        // Crossing from dry land to submerged terrain must stop at the
        // bank even when a 2× or dropped-frame step jumps over the polygon.
        let rightDry = CGPoint(x: reference.midX, y: watery.frame.midY)
        let floodedCenter = CGPoint(x: watery.frame.midX, y: watery.frame.midY)
        let blockedApproach = TerrainHazards.resolveMovement(
            from: rightDry, to: floodedCenter, patches: patches, radius: 12)
        precondition(!watery.contains(blockedApproach, margin: 12),
                     "Pilot must not walk into water")
        precondition(blockedApproach != floodedCenter)
        let crossingStep = CGPoint(x: watery.frame.minX - 14, y: watery.frame.midY)
        let sweptResult = TerrainHazards.resolveMovement(
            from: rightDry, to: crossingStep, patches: patches, radius: 12)
        precondition(!watery.contains(sweptResult, margin: 12),
                     "Long steps must not tunnel across deep water")
        let blockedCenter = CGPoint(x: patches[2].frame.midX, y: patches[2].frame.midY)
        precondition(!TerrainHazards.spawnAllowed(blockedCenter, radius: 15, patches: patches))
        precondition(TerrainHazards.spawnAllowed(entry, radius: 15, patches: patches))
        let toxicPatches = TerrainHazards.patches(world: 1, room: 12, bounds: reference)
        precondition(toxicPatches.count == 3)
        precondition(!toxicPatches.contains { $0.kind == .water })
        precondition(toxicPatches[0].outline.count >= 10)
        precondition(toxicPatches.filter { $0.kind == .acid }.count == 2)
        precondition(toxicPatches[0].frame.intersection(toxicPatches[1].frame).isNull,
                     "Acid pockets should remain separate, not form one oversized pool")
        precondition(toxicPatches[0].frame.height <= reference.height * 0.25)
        // Separate pockets must retain real damage and collision behavior.
        let secondaryAcid = CGPoint(x: toxicPatches[1].frame.midX,
                                    y: toxicPatches[1].frame.midY)
        precondition(TerrainHazards.acidTouches(
            secondaryAcid, patches: toxicPatches, at: 2.5))
        precondition(!TerrainHazards.acidTouches(
            secondaryAcid, patches: toxicPatches, at: 5.5))
        let secondWater = CGPoint(x: patches[1].frame.midX,
                                  y: patches[1].frame.midY)
        precondition(TerrainHazards.blocksMovement(
            secondWater, patches: patches),
            "Second water pocket must block movement")

        let toxic = CGPoint(x: toxicPatches[0].frame.midX, y: toxicPatches[0].frame.midY)
        precondition(!TerrainHazards.acidTouches(toxic, patches: toxicPatches, at: 1.5))
        precondition(TerrainHazards.acidTouches(toxic, patches: toxicPatches, at: 2.5))
        precondition(!TerrainHazards.acidTouches(toxic, patches: toxicPatches, at: 5.5))
        precondition(!TerrainHazards.acidTouches(entry, patches: toxicPatches, at: 2.5))
        for room in 1...20 {
            let sections = TerrainHazards.patches(world: 1, room: room, bounds: reference)
            for fraction in 0...20 {
                let p = CGPoint(x: reference.midX, y: reference.minY +
                    reference.height * CGFloat(fraction) / 20)
                precondition(!sections.contains { $0.contains(p, margin: 14) },
                             "Acid spill must leave an unobstructed central route")
            }
        }
        // Every detached hazard remains navigable across supported screen sizes.
        // Check both parity variants so room alternation cannot introduce
        // overlapping obstacles or block the center escape lane.
        for screen in [CGSize(width: 320, height: 568),
                       CGSize(width: 393, height: 852),
                       CGSize(width: 768, height: 1024)] {
            let field = RoomRules.bounds(for: screen)
            for world in 1...3 {
                for roomNumber in [1, 2, 9, 20] {
                    let terrain = TerrainHazards.patches(
                        world: world, room: roomNumber, bounds: field)
                    precondition(terrain.count == 3,
                                 "Each biome needs two detached pockets and rubble")
                    precondition(terrain[0].frame.intersection(terrain[1].frame).isNull,
                                 "Secondary pocket must not overlap the primary")
                    precondition(terrain[1].frame.intersection(terrain[2].frame).isNull,
                                 "Secondary pocket must not overlap rubble")
                    for step in 0...24 {
                        let lanePoint = CGPoint(
                            x: field.midX,
                            y: field.minY + field.height * CGFloat(step) / 24)
                        precondition(!terrain.contains {
                            $0.contains(lanePoint, margin: 14)
                        }, "Center lane must remain clear on all devices")
                    }
                }
            }
        }
        // Actual extraction pathfinding must validate the complete walking
        // approach, not just a visually clear destination point.
        for screen in [CGSize(width: 320, height: 568),
                       CGSize(width: 393, height: 852),
                       CGSize(width: 768, height: 1024)] {
            let field = ArenaLayout.bounds(for: screen)
            let edgeInlet = CGRect(x: field.midX - 65, y: field.midY + 28,
                                   width: 130, height: 70)
            let wall = TerrainHazards.Patch(kind: .rubble,
                                            frame: edgeInlet, outline: [])
            for world in 0...2 {
                for room in [5, 6, 8, 10, 14, 17, 18] {
                    let patches = TerrainHazards.patches(
                        world: world, room: room, bounds: field)
                    let pilots = [
                        CGPoint(x: field.midX, y: field.minY + 55),
                        CGPoint(x: field.midX, y: field.midY),
                        CGPoint(x: field.minX + 45, y: field.midY),
                        CGPoint(x: field.maxX - 45, y: field.midY),
                        CGPoint(x: field.midX, y: field.maxY - 50)
                    ]
                    for pilot in pilots where !TerrainHazards.blocksMovement(
                        pilot, patches: patches, radius: 12) {
                        let exit = TerrainHazards.extractionPosition(
                            near: pilot, in: field, patches: patches)
                        precondition(!TerrainHazards.blocksMovement(
                            exit, patches: patches, radius: 12))
                        precondition(TerrainHazards.extractionApproachIsClear(
                            from: pilot, to: exit, patches: patches))
                        precondition(field.contains(exit),
                            "Extraction orb must remain inside the arena")
                    }
                }
            }
            let south = CGPoint(x: field.midX, y: field.minY + 55)
            precondition(TerrainHazards.extractionPosition(
                near: south, in: field, patches: []) ==
                CGPoint(x: field.midX, y: field.midY),
                "Clear survival arenas must place the extraction orb at center")
            let from = CGPoint(x: field.midX, y: field.midY)
            let blocked = CGPoint(x: field.midX, y: field.midY + 125)
            precondition(!TerrainHazards.extractionApproachIsClear(
                from: from, to: blocked, patches: [wall]),
                "Portal may not appear across an intervening rubble barrier")
            let alternate = TerrainHazards.extractionPosition(
                near: from, in: field, patches: [wall])
            precondition(alternate != blocked)
            precondition(TerrainHazards.extractionApproachIsClear(
                from: from, to: alternate, patches: [wall]))
            // In a fully trapped location, never strand the pilot because
            // a distant portal is unreachable.
            let box = TerrainHazards.Patch(kind: .rubble, frame: CGRect(
                x: from.x - 47, y: from.y - 47, width: 94, height: 94), outline: [])
            precondition(TerrainHazards.extractionPosition(
                near: from, in: field, patches: [box]) == from)
        }
        // Active-state transitions, not every simulation frame, should drive
        // a redraw. Two 6-second cycles contain four visual transitions.
        var priorAcidOn = TerrainHazards.acidActive(at: 0)
        var visualTransitions = 0
        for frame in 1...720 {
            let acidOn = TerrainHazards.acidActive(at: Double(frame) / 60)
            if acidOn != priorAcidOn {
                visualTransitions += 1
                priorAcidOn = acidOn
            }
        }
        precondition(visualTransitions == 4)
        // Both small and large phones retain the guaranteed safe corridor.
        for screen in [CGSize(width: 320, height: 568), CGSize(width: 768, height: 1024)] {
            let arena = RoomRules.bounds(for: screen)
            let localPatches = TerrainHazards.patches(world: 2, room: 17, bounds: arena)
            for i in 0...25 {
                let p = CGPoint(x: arena.midX,
                    y: arena.minY + arena.height * CGFloat(i) / 25)
                precondition(!localPatches.contains { $0.contains(p, margin: 14) })
            }
        }
        precondition(!RoomRules.isCleared(spawned: 0, target: 0, living: 0))
        precondition(!RoomRules.isCleared(spawned: 4, target: 7, living: 0), "Pending spawns keep exit locked")
        precondition(!RoomRules.isCleared(spawned: 7, target: 7, living: 1), "Last enemy keeps exit locked")
        precondition(RoomRules.isCleared(spawned: 7, target: 7, living: 0))
        print("Room geometry, safe spawns, physical portal entry, and clear conditions passed")
    }
}
