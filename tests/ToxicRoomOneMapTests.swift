import Foundation
import SpriteKit

/// Native CoreGraphics regression tests for the actual Room 1 polygons, not
/// a duplicate approximation or a synthetic layout.
@main struct ToxicRoomOneMapTests {
    static func main() {
        let landscape = AuthoredRoomLandscape.make(asset: ToxicRoomOneMap.asset,
            textureSize: CGSize(width: 1448, height: 1086),
            inside: ToxicRoomOneMap.worldFrame)!
        guard let patches = ToxicRoomOneMap.patches(in: landscape) else {
            preconditionFailure("Invalid authored polygon")
        }
        let solids = patches.filter { $0.kind == .rubble }
        let acids = patches.filter { $0.kind == .acid }
        precondition(solids.count == 10 && acids.count == 4)
        let entry = landscape.worldPoint(ToxicRoomOneMap.entry)
        let exit = landscape.worldPoint(ToxicRoomOneMap.exit)
        let spill = landscape.worldPoint(ToxicRoomOneMap.uv(380,640))
        let start = landscape.worldPoint(ToxicRoomOneMap.uv(530,420))
        let end = landscape.worldPoint(ToxicRoomOneMap.uv(260,250))
        precondition(!TerrainHazards.blocksMovement(entry, patches: patches, radius: 12))
        precondition(!TerrainHazards.blocksMovement(exit, patches: patches, radius: 12))
        precondition(TerrainHazards.extractionApproachIsClear(from: entry, to: exit,
            patches: patches, collisionRadius: 12))
        let gateArrival = TerrainHazards.resolveMovement(from: entry, to: exit,
            patches: patches, radius: 12)
        precondition(RoomRules.enteredGate(pilot: gateArrival, gate: exit))
        let spillArrival = TerrainHazards.resolveMovement(from: entry, to: spill,
            patches: patches, radius: 12)
        precondition(hypot(spillArrival.x-spill.x, spillArrival.y-spill.y) < 0.01)
        precondition(TerrainHazards.acidTouches(spillArrival, patches: patches, at: 2.5))
        precondition(!TerrainHazards.acidTouches(spillArrival, patches: patches, at: 0.5))
        precondition(!TerrainHazards.acidTouches(entry, patches: patches, at: 2.5))
        precondition(!TerrainHazards.blocksMovement(start, patches: patches, radius: 12))
        precondition(TerrainHazards.blocksMovement(end, patches: patches, radius: 12))
        let stopped = TerrainHazards.resolveMovement(from: start, to: end,
            patches: patches, radius: 12)
        precondition(hypot(stopped.x-end.x, stopped.y-end.y) > 20)
        precondition(!TerrainHazards.blocksMovement(stopped, patches: patches, radius: 12))
        let anchors = ToxicRoomOneMap.spawns.map { landscape.worldPoint($0) }
        for radius: CGFloat in [14,17,23,26] {
            for anchor in anchors {
                precondition(TerrainHazards.spawnAllowed(anchor, radius: radius, patches: patches))
                precondition(!acids.contains { $0.contains(anchor, margin: radius) })
                let next = ToxicRoomOneMap.waypoint(in: landscape, from: anchor,
                    to: entry, radius: radius, patches: patches)
                precondition(next != nil, "Spawn cannot reach entry through mapped navigation")
                precondition(TerrainHazards.extractionApproachIsClear(from: anchor, to: next!,
                    patches: patches, collisionRadius: radius))
            }
            for slot in 0..<anchors.count {
                precondition(ToxicRoomOneMap.spawn(in: landscape, patches: patches,
                    radius: radius, pilot: entry, slot: slot) != nil)
            }
        }
        print("Toxic Room 1 native geometry passed: 14 mapped patches, portal and acid routes, swept collision, 28 spawn/navigation checks.")
    }
}
