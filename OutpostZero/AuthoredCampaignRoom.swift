import SpriteKit
import ImageIO

/// A room's source artwork and all gameplay placements share one transform.
struct AuthoredCampaignRoom {
    static let frostWorldID = 3

    static func requiresAuthoredLandscape(worldID: Int, floor: Int) -> Bool {
        (worldID == 1 || worldID == frostWorldID) && (1...30).contains(floor)
    }

    // The packaged PNG's pixel dimensions, not UIKit point size or device scale,
    // define the traced map. Accept the two XcodeGen resource layouts explicitly.
    private static func resourceURL(_ name: String, extension ext: String, worldID: Int) -> URL? {
        let folder = worldID == frostWorldID ? "FrostLandscapes" : "ToxicLandscapes"
        return Bundle.main.url(forResource: name, withExtension: ext) ??
            Bundle.main.url(forResource: name, withExtension: ext, subdirectory: folder)
    }

    let worldID: Int
    let cameraReferenceHeight: CGFloat
    let landscape: AuthoredRoomLandscape
    let texture: SKTexture
    let entry: CGPoint
    let exit: CGPoint
    let patches: [TerrainHazards.Patch]
    let anchors: [CGPoint]
    let isPilot: Bool
    let isSurvival: Bool
    let presentation: ToxicRoomPresentation?
    private let routes: Routes?

    struct Trace: Decodable {
        let floor: Int
        let asset: String
        let width: Int
        let height: Int
        let solid: [[[Int]]]
        let acid: [[[Int]]]
        let entry: [Int]
        let exit: [Int]
        let navigation: [[Int]]

        private static func load(_ resource: String, floors: ClosedRange<Int>, worldID: Int) -> [Trace] {
            guard let url = AuthoredCampaignRoom.resourceURL(resource, extension: "json", worldID: worldID),
                  let data = try? Data(contentsOf: url),
                  let traces = try? JSONDecoder().decode([Trace].self, from: data),
                  traces.map(\.floor) == Array(floors) else { return [] }
            return traces
        }

        private static let toxic = load("toxic_room_maps", floors: 2...30, worldID: 1)
        private static let frost = load("frost_room_maps", floors: 1...30, worldID: AuthoredCampaignRoom.frostWorldID)

        static func room(_ floor: Int, worldID: Int) -> Self? {
            if worldID == 1 && (2...30).contains(floor) && !toxic.isEmpty { return toxic[floor - 2] }
            if worldID == AuthoredCampaignRoom.frostWorldID && (1...30).contains(floor) && !frost.isEmpty {
                return frost[floor - 1]
            }
            return nil
        }
    }

    static func make(worldID: Int, floor: Int, survival: Bool) -> Self? {
        let trace = Trace.room(floor, worldID: worldID)
        let pilot = worldID == 1 && floor == 1
        guard pilot || trace != nil else { return nil }
        let asset = trace?.asset ?? ToxicRoomOneMap.asset
        guard let url = resourceURL(asset, extension: "png", worldID: worldID),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let pixels = CGImageSourceCreateImageAtIndex(source, 0, nil),
              pixels.width == (trace?.width ?? 1448),
              pixels.height == (trace?.height ?? 1086) else {
            print("[LANDSCAPE ERROR] worldID=\(worldID) floor=\(floor) asset=\(asset) missing or invalid PNG")
            return nil
        }
        let image = UIImage(cgImage: pixels, scale: 1, orientation: .up)

        let presentation = worldID == 1 ? ToxicRoomPresentation.refinement[floor] : nil
        let texture = survival && presentation != nil
            ? ToxicRoomPresentation.survivalTexture(from: image) : SKTexture(image: image)
        texture.filteringMode = .linear
        let frost = worldID == frostWorldID
        let height: CGFloat = frost ? (survival ? 1480 : 1040)
            : ToxicRoomOneMap.worldFrame.height * (survival ? 2.42 : 1)
        let referenceHeight: CGFloat = frost ? (survival ? 940 : 780)
            : (survival ? ToxicRoomOneMap.worldFrame.height * 1.60 : height)
        let width = height * image.size.width / image.size.height
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        guard let landscape = AuthoredRoomLandscape.make(asset: asset,
                  textureSize: image.size, inside: bounds) else { return nil }

        guard let trace else {
            guard let patches = ToxicRoomOneMap.patches(in: landscape) else { return nil }
            return Self(worldID: worldID, cameraReferenceHeight: referenceHeight,
                        landscape: landscape, texture: texture,
                        entry: landscape.worldPoint(ToxicRoomOneMap.entry),
                        exit: landscape.worldPoint(ToxicRoomOneMap.exit),
                        patches: patches, anchors: [], isPilot: true, isSurvival: false, presentation: nil, routes: nil)
        }

        func uv(_ coordinate: [Int]) -> CGPoint {
            CGPoint(x: CGFloat(coordinate[0]) / 100, y: CGFloat(coordinate[1]) / 100)
        }

        guard (trace.solid + trace.acid).allSatisfy({ polygon in
            polygon.count >= 3 && polygon.allSatisfy { $0.count == 2 }
        }), trace.entry.count == 2, trace.exit.count == 2,
            trace.navigation.allSatisfy({ $0.count == 2 }) else { return nil }
        let solids = trace.solid.compactMap {
            landscape.patch(kind: .rubble, vertices: $0.map(uv))
        }
        let acids = trace.acid.compactMap {
            landscape.patch(kind: .acid, vertices: $0.map(uv))
        }
        guard solids.count == trace.solid.count, acids.count == trace.acid.count else { return nil }
        let patches = solids + acids
        let entry = landscape.worldPoint(uv(trace.entry))
        let exit = landscape.worldPoint(uv(trace.exit))
        let columns = survival ? Array(stride(from: 13, through: 93, by: 8)) : [16, 28, 40, 50, 60, 72, 84]
        let rows = survival ? Array(stride(from: 20, through: 92, by: 8)) : [29, 40, 50, 60, 71, 82]
        let grid = rows.flatMap { y in columns.map { x in [x, y] } }
        let anchors = (trace.navigation + grid).map { landscape.worldPoint(uv($0)) }
            .filter { isSafe($0, radius: 14, patches: patches) }
        return Self(worldID: worldID, cameraReferenceHeight: referenceHeight,
                        landscape: landscape, texture: texture, entry: entry, exit: exit,
                    patches: patches, anchors: anchors, isPilot: false, isSurvival: survival,
                    presentation: presentation, routes: Routes(anchors: anchors, solids: solids))
    }

    private static func isSafe(_ point: CGPoint, radius: CGFloat,
                               patches: [TerrainHazards.Patch]) -> Bool {
        TerrainHazards.spawnAllowed(point, radius: radius, patches: patches) &&
            !patches.contains { $0.kind == .acid && $0.contains(point, margin: radius) }
    }

    func spawn(radius: CGFloat, pilot: CGPoint, slot: Int, isBoss: Bool) -> CGPoint? {
        if isPilot {
            return ToxicRoomOneMap.spawn(in: landscape, patches: patches, radius: radius,
                                         pilot: pilot, slot: slot)
        }
        let candidates = anchors.filter { point in
            hypot(point.x - pilot.x, point.y - pilot.y) >= radius + 75 &&
                Self.isSafe(point, radius: radius, patches: patches)
        }
        guard !candidates.isEmpty else { return nil }
        if isBoss, let center = candidates
            .filter({ TerrainHazards.extractionApproachIsClear(from: entry, to: $0,
                      patches: patches, collisionRadius: radius) })
            .min(by: { bossDistance($0) < bossDistance($1) }) {
            return center
        }
        for offset in candidates.indices {
            let point = candidates[(max(0, slot) * 7 + offset) % candidates.count]
            if waypoint(from: point, to: entry, radius: radius) != nil {
                return point
            }
        }
        return nil
    }

    private func bossDistance(_ point: CGPoint) -> CGFloat {
        hypot(point.x - landscape.frame.midX, point.y - landscape.frame.height * 0.52)
    }

    func waypoint(from start: CGPoint, to target: CGPoint, radius: CGFloat) -> CGPoint? {
        if isPilot {
            return ToxicRoomOneMap.waypoint(in: landscape, from: start, to: target,
                                             radius: radius, patches: patches)
        }
        return routes?.waypoint(from: start, to: target, radius: radius)
    }

    /// Static links are shared by all actors of the same clearance radius.
    /// Moving endpoints still receive live checks against the authored banks.
    private final class Routes {
        private struct Obstacle {
            let patch: TerrainHazards.Patch
            let edges: [AuthoredTerrainSegment]

            init(_ patch: TerrainHazards.Patch) {
                self.patch = patch
                let vertices = patch.outline.map {
                    CGPoint(x: patch.frame.midX + $0.x * patch.frame.width,
                            y: patch.frame.midY + $0.y * patch.frame.height)
                }
                edges = vertices.indices.map {
                    AuthoredTerrainSegment(a: vertices[$0], b: vertices[($0 + 1) % vertices.count])
                }
            }

            func intersects(_ segment: AuthoredTerrainSegment, clearance: CGFloat) -> Bool {
                let extent = segment.bounds.insetBy(dx: -clearance, dy: -clearance)
                let frame = patch.frame
                guard extent.minX <= frame.maxX, extent.maxX >= frame.minX,
                      extent.minY <= frame.maxY, extent.maxY >= frame.minY else { return false }
                return patch.contains(segment.a) || patch.contains(segment.b) ||
                    edges.contains { segment.isWithin(clearance, of: $0) }
            }
        }

        private let anchors: [CGPoint]
        private let solids: [TerrainHazards.Patch]
        private let obstacles: [Obstacle]
        private var linksByRadius: [CGFloat: [[Int]]] = [:]

        init(anchors: [CGPoint], solids: [TerrainHazards.Patch]) {
            self.anchors = anchors
            self.solids = solids
            obstacles = solids.map(Obstacle.init)
        }

        private func clear(_ a: CGPoint, _ b: CGPoint, radius: CGFloat) -> Bool {
            let segment = AuthoredTerrainSegment(a: a, b: b)
            return !obstacles.contains { $0.intersects(segment, clearance: radius) }
        }

        private func distanceSquared(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
            let dx = a.x - b.x, dy = a.y - b.y
            return dx * dx + dy * dy
        }

        private func orderedAnchors(near point: CGPoint) -> [Int] {
            anchors.enumerated().map { (index: $0.offset, distance: distanceSquared($0.element, point)) }
                .sorted { $0.distance < $1.distance }.map { $0.index }
        }

        private func links(radius: CGFloat) -> [[Int]] {
            if let cached = linksByRadius[radius] { return cached }
            var result = Array(repeating: [Int](), count: anchors.count)
            let usable = Set(anchors.indices.filter {
                !TerrainHazards.blocksMovement(anchors[$0], patches: solids, radius: radius)
            })
            for i in anchors.indices where usable.contains(i) {
                let near = orderedAnchors(near: anchors[i]).lazy.filter { usable.contains($0) }.prefix(13)
                for j in near where j != i && !result[i].contains(j) {
                    if clear(anchors[i], anchors[j], radius: radius) {
                        result[i].append(j)
                        result[j].append(i)
                    }
                }
            }
            linksByRadius[radius] = result
            return result
        }

        func waypoint(from start: CGPoint, to target: CGPoint, radius: CGFloat) -> CGPoint? {
            if clear(start, target, radius: radius) { return target }
            // A larger enemy cannot occupy a pilot's position against a bank.
            // The existing steering fallback can still approach that position.
            guard !TerrainHazards.blocksMovement(target, patches: solids, radius: radius) else { return nil }
            let graph = links(radius: radius)
            let origins = orderedAnchors(near: start)
            let destinations = orderedAnchors(near: target)
            let ends = Set(destinations.lazy.filter { self.clear(self.anchors[$0], target, radius: radius) }.prefix(4))
            var queue = Array(origins.lazy.filter {
                self.distanceSquared(start, self.anchors[$0]) > 9 &&
                    self.clear(start, self.anchors[$0], radius: radius)
            }.prefix(4))
            guard !ends.isEmpty, !queue.isEmpty else { return nil }
            var firstStep = Dictionary(uniqueKeysWithValues: queue.map { ($0, $0) })
            var cursor = 0
            while cursor < queue.count {
                let node = queue[cursor]
                cursor += 1
                if ends.contains(node), let first = firstStep[node] { return anchors[first] }
                for next in graph[node] where firstStep[next] == nil {
                    firstStep[next] = firstStep[node]
                    queue.append(next)
                }
            }
            // Preserve uncommon long links in a narrow or irregular arena.
            return ToxicRoomOneMap.route(from: start, to: target, via: anchors) {
                self.clear($0, $1, radius: radius)
            }
        }
    }
}
